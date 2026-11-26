import Foundation
import SwiftUI

@MainActor
final class AppModel: ObservableObject {
    @Published var config = ConnectionConfig.load()
    @Published var user = ""
    @Published var password = ""
    @Published var remember = false
    @Published var sites = SiteID.allCases.map { SiteState(id: $0) }
    @Published var log: [LogLine] = []
    @Published var repl: [ReplRow] = []
    @Published var testResults: [SiteID: String] = [:]
    @Published var isConnected = false
    @Published var showConnection = true
    @Published var busy = false

    @Published var expected: [SiteID: Set<SiteID>] = [.dc1: [.dc1, .dc2], .dc2: [.dc1, .dc2], .dc3: [.dc3, .dc1, .dc2], .dc4: [.dc4, .dc1, .dc2]]
    @Published var matrix: [String: CorrCell] = [:]
    @Published var matrixUpdated: Date?
    @Published var corrBusy = false

    private var runId = String(UUID().uuidString.prefix(8))
    private var workers: [SiteID: SiteWorker] = [:]
    private var loopTask: Task<Void, Never>?
    private var probing = false
    private var tick = 0

    init() {
        if let saved = KeychainStore.load() {
            user = saved.user
            password = saved.password
            remember = true
        }
    }

    private var credentials: Credentials { Credentials(user: user, password: password) }

    private func index(_ site: SiteID) -> Int { site.rawValue - 1 }

    private func addLog(_ site: SiteID?, _ text: String, error: Bool = false) {
        log.append(LogLine(site: site, text: text, isError: error))
        if log.count > 200 { log.removeFirst(log.count - 200) }
    }

    func forgetCredentials() {
        KeychainStore.delete()
        user = ""
        password = ""
        remember = false
    }

    func connect() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        testResults = [:]
        var anyOK = false
        for site in SiteID.allCases {
            do {
                let db = try await DB.connect(host: config.host, port: config.port(site), credentials: credentials, database: config.database)
                await db.close()
                testResults[site] = "OK"
                anyOK = true
            } catch {
                testResults[site] = DB.describe(error)
            }
        }
        guard anyOK else { return }
        config.save()
        if remember { KeychainStore.save(credentials) } else { KeychainStore.delete() }
        await stopAllWorkers()
        runId = String(UUID().uuidString.prefix(8))
        isConnected = true
        showConnection = false
        addLog(nil, "Connecté à \(config.host), base \(config.database)")
        startLoop()
    }

    func prepareTables() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        for site in SiteID.allCases {
            do {
                try await DB.use(host: config.host, port: config.port(site), credentials: credentials, database: config.database) { db in
                    for sql in DB.createStatements(for: site) { try await db.run(sql) }
                }
                testResults[site] = "Tables prêtes"
                addLog(site, "Tables prêtes : \(site.tables.joined(separator: ", "))")
            } catch {
                testResults[site] = DB.describe(error)
                addLog(site, "Préparation des tables : \(DB.describe(error))", error: true)
            }
        }
    }

    func apply(_ site: SiteID) {
        let s = sites[index(site)]
        Task {
            if s.enabled {
                let w = worker(for: site)
                await w.setParams(rate: s.rate, mix: s.mix)
                await w.start()
            } else {
                await workers[site]?.stop()
            }
            await workers[site]?.setParams(rate: s.rate, mix: s.mix)
        }
    }

    private func worker(for site: SiteID) -> SiteWorker {
        if let w = workers[site] { return w }
        let w = SiteWorker(site: site, host: config.host, port: config.port(site), credentials: credentials, database: config.database, runId: runId)
        workers[site] = w
        return w
    }

    private func stopAllWorkers() async {
        for (_, w) in workers { await w.stop() }
        workers = [:]
        for i in sites.indices { sites[i].enabled = false; sites[i].state = "Arrêté"; sites[i].qps = 0 }
    }

    private func startLoop() {
        loopTask?.cancel()
        loopTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                await self?.step()
            }
        }
    }

    private func step() async {
        tick += 1
        for site in SiteID.allCases {
            let i = index(site)
            guard let w = workers[site] else { continue }
            let snap = await w.drain()
            sites[i].qps = snap.ok
            sites[i].errors += snap.err
            sites[i].total += snap.ok
            sites[i].state = snap.state
            sites[i].lastError = snap.lastError
            if let sample = snap.sample { addLog(site, "\(sample) ok") }
            if snap.err > 0, let e = snap.lastError { addLog(site, e, error: true) }
        }
        for i in sites.indices {
            sites[i].history.append(sites[i].qps)
            if sites[i].history.count > 60 { sites[i].history.removeFirst() }
        }
        if tick % 2 == 0 { await probeReplication() }
    }

    nonisolated static func cellKey(_ table: String, _ site: SiteID) -> String { "\(table)|\(site.rawValue)" }

    nonisolated static func columns(for table: String) -> [String] {
        if table == SiteID.centralTable { return ["origin_site", "run_id", "seq", "origin_server", "label", "created_at"] }
        return ["id", "label", "amount", "status", "created_at", "origin_site", "origin_server", "run_id", "seq"]
    }

    func refreshMatrix() async {
        guard isConnected, !corrBusy else { return }
        corrBusy = true
        defer { corrBusy = false }
        let cfg = config
        let creds = credentials
        var result: [String: CorrCell] = [:]
        await withTaskGroup(of: [String: CorrCell].self) { group in
            for read in SiteID.allCases {
                group.addTask { await Self.scan(readSite: read, cfg: cfg, creds: creds) }
            }
            for await part in group { result.merge(part) { $1 } }
        }
        matrix = result
        matrixUpdated = Date()
    }

    nonisolated static func scan(readSite: SiteID, cfg: ConnectionConfig, creds: Credentials) async -> [String: CorrCell] {
        var out: [String: CorrCell] = [:]
        do {
            let db = try await DB.connect(host: cfg.host, port: cfg.port(readSite), credentials: creds, database: cfg.database)
            for table in SiteID.allTables {
                let key = cellKey(table, readSite)
                do {
                    let rows = try await db.simple("SELECT COALESCE(origin_site,'?') AS o, COUNT(*) AS c FROM \(table) GROUP BY o")
                    var cell = CorrCell()
                    for r in rows { cell.origins[r.column("o")?.string ?? "?"] = r.column("c")?.int ?? 0 }
                    out[key] = cell
                } catch {
                    out[key] = CorrCell(error: DB.describe(error))
                }
            }
            await db.close()
        } catch {
            for table in SiteID.allTables { out[cellKey(table, readSite)] = CorrCell(error: DB.describe(error)) }
        }
        return out
    }

    func fetchRows(readSite: SiteID, table: String, origin: SiteID?) async -> (cols: [String], rows: [[String]], error: String?) {
        let cfg = config
        let creds = credentials
        let cols = Self.columns(for: table)
        let select = cols.map { "CAST(\($0) AS CHAR) AS \($0)" }.joined(separator: ", ")
        let filter = origin.map { " WHERE origin_site = '\($0.name)'" } ?? ""
        do {
            let order = table == SiteID.centralTable ? "\(table).created_at DESC, \(table).seq DESC" : "\(table).id DESC"
            let rows = try await DB.use(host: cfg.host, port: cfg.port(readSite), credentials: creds, database: cfg.database) { db in
                try await db.simple("SELECT \(select) FROM \(table)\(filter) ORDER BY \(order) LIMIT 100")
            }
            return (cols, rows.map { r in cols.map { r.column($0)?.string ?? "" } }, nil)
        } catch {
            return (cols, [], DB.describe(error))
        }
    }

    private func probeReplication() async {
        guard !probing else { return }
        probing = true
        defer { probing = false }
        let cfg = config
        let creds = credentials
        var results: [SiteID: ProbeResult] = [:]
        await withTaskGroup(of: (SiteID, ProbeResult).self) { group in
            for site in SiteID.allCases {
                group.addTask {
                    (site, await ReplicationMonitor.probe(host: cfg.host, port: cfg.port(site), credentials: creds, database: cfg.database))
                }
            }
            for await (site, result) in group { results[site] = result }
        }
        var rows: [ReplRow] = []
        for site in SiteID.allCases {
            guard let r = results[site] else { continue }
            sites[index(site)].gtid = r.gtid ?? "—"
            var gap: Int?
            if let peer = site.peer, let mine = r.gtid, let theirs = results[peer]?.gtid {
                gap = Gtid(mine).behind(Gtid(theirs))
            }
            if let link = r.links.first {
                rows.append(ReplRow(id: site, source: link.source, lag: link.lag, io: link.io, sql: link.sql,
                                    gtid: r.gtid ?? "—", gtidGap: gap, error: link.error))
            } else {
                rows.append(ReplRow(id: site, source: "aucune réplication", lag: nil, io: "—", sql: "—",
                                    gtid: r.gtid ?? "—", gtidGap: gap, error: r.error))
            }
        }
        repl = rows
    }
}
