import Foundation
import MySQLNIO

actor SiteWorker {
    struct Snapshot {
        var ok: Int
        var err: Int
        var state: String
        var lastError: String?
        var sample: String?
    }

    private static let labels = ["Alice", "Bruno", "Chloé", "David", "Emma", "Farid", "Gaëlle", "Hugo", "Inès", "Jules"]
    private static let statuses = ["new", "paid", "shipped", "done"]

    let site: SiteID
    private let host: String
    private let port: Int
    private let credentials: Credentials
    private let database: String
    private let runId: String
    private var seq = 0

    private var rate = 0.0
    private var mix = Mix()
    private var ok = 0
    private var err = 0
    private var state = "Arrêté"
    private var lastError: String?
    private var sample: String?
    private var task: Task<Void, Never>?

    init(site: SiteID, host: String, port: Int, credentials: Credentials, database: String, runId: String) {
        self.runId = runId
        self.site = site
        self.host = host
        self.port = port
        self.credentials = credentials
        self.database = database
    }

    func setParams(rate: Double, mix: Mix) {
        self.rate = rate
        self.mix = mix
    }

    func start() {
        guard task == nil else { return }
        state = "Connexion…"
        task = Task { await self.loop() }
    }

    func stop() {
        task?.cancel()
        task = nil
        state = "Arrêté"
    }

    func drain() -> Snapshot {
        let s = Snapshot(ok: ok, err: err, state: state, lastError: lastError, sample: sample)
        ok = 0
        err = 0
        sample = nil
        return s
    }

    private func loop() async {
        var db: DB?
        var maxOrder = 0
        while !Task.isCancelled {
            if rate <= 0 {
                state = "Débit à 0"
                try? await Task.sleep(nanoseconds: 200_000_000)
                continue
            }
            do {
                if db == nil {
                    state = "Connexion…"
                    let d = try await DB.connect(host: host, port: port, credentials: credentials, database: database)
                    do {
                        let rows = try await d.simple("SELECT COALESCE(MAX(id),0) AS m FROM \(site.dataTable)")
                        maxOrder = rows.first?.column("m")?.int ?? 0
                    } catch {
                        await d.close()
                        throw error
                    }
                    db = d
                }
                if let d = db { try await operate(d, &maxOrder) }
                ok += 1
                state = "Actif"
            } catch {
                if Task.isCancelled { break }
                err += 1
                lastError = DB.describe(error)
                state = "Erreur"
                await db?.close()
                db = nil
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                continue
            }
            try? await Task.sleep(nanoseconds: UInt64(1_000_000_000 / max(rate, 0.1)))
        }
        await db?.close()
    }

    private func operate(_ db: DB, _ maxOrder: inout Int) async throws {
        let t = site.dataTable
        let r = Double.random(in: 0..<mix.total)
        if r < mix.select {
            if Int.random(in: 0..<5) == 0 {
                try await db.run("SELECT origin_site, label FROM \(SiteID.centralTable) ORDER BY created_at DESC LIMIT 5")
                sample = "SELECT \(SiteID.centralTable)"
            } else {
                let from = Int.random(in: 0...max(maxOrder, 1))
                try await db.run("SELECT id, label, amount FROM \(t) WHERE id >= ? ORDER BY id LIMIT 5", [MySQLData(int: from)])
                sample = "SELECT \(t)"
            }
        } else if r < mix.select + mix.insert || maxOrder == 0 {
            seq += 1
            let origin = [MySQLData(string: site.name), MySQLData(string: runId), MySQLData(int: seq)]
            if Int.random(in: 0..<10) == 9 {
                try await db.run("INSERT INTO \(SiteID.centralTable) (origin_site, run_id, seq, origin_server, label) VALUES (?, ?, ?, @@server_id, ?)",
                                 origin + [MySQLData(string: "ref-\(site.name)-\(seq)")])
                sample = "INSERT \(SiteID.centralTable)"
            } else {
                try await db.run("INSERT INTO \(t) (label, amount, status, origin_site, origin_server, run_id, seq) VALUES (?, ?, 'new', ?, @@server_id, ?, ?)",
                                 [MySQLData(string: Self.labels.randomElement()!),
                                  MySQLData(double: Double(Int.random(in: 500...50000)) / 100)] + origin)
                maxOrder += 1
                sample = "INSERT \(t)"
            }
        } else {
            try await db.run("UPDATE \(t) SET status = ?, amount = ? WHERE id = ?",
                             [MySQLData(string: Self.statuses.randomElement()!),
                              MySQLData(double: Double(Int.random(in: 500...50000)) / 100),
                              MySQLData(int: Int.random(in: 1...maxOrder))])
            sample = "UPDATE \(t)"
        }
    }
}
