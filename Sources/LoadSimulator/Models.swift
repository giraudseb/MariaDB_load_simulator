import Foundation

enum SiteID: Int, CaseIterable, Identifiable, Codable {
    case dc1 = 1, dc2, dc3, dc4

    var id: Int { rawValue }
    var name: String { "DC\(rawValue)" }
    var prefix: String { "dc\(rawValue)" }
    var isPrincipal: Bool { rawValue <= 2 }
    var role: String { isPrincipal ? "site principal" : "DB\(rawValue) + CLIENTS" }
    var defaultPort: Int { [4000, 4001, 4010, 4011][rawValue - 1] }
    var peer: SiteID? { self == .dc1 ? .dc2 : (self == .dc2 ? .dc1 : nil) }

    static let centralTable = "central_catalog"
    static var allTables: [String] { allCases.flatMap(\.tables) + [centralTable] }
    var dataTable: String { "\(prefix)_data" }
    var tables: [String] { [dataTable] }
}

struct ConnectionConfig: Codable, Equatable {
    var host = "127.0.0.1"
    var ports: [Int] = SiteID.allCases.map(\.defaultPort)
    var database = ""

    func port(_ site: SiteID) -> Int { ports[site.rawValue - 1] }

    private static let key = "connectionConfig"

    static func load() -> ConnectionConfig {
        guard let data = UserDefaults.standard.data(forKey: key),
              let cfg = try? JSONDecoder().decode(ConnectionConfig.self, from: data),
              cfg.ports.count == SiteID.allCases.count else { return ConnectionConfig() }
        return cfg
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }
}

struct Credentials: Codable, Equatable {
    var user: String
    var password: String
}

struct Mix: Equatable {
    var select = 60.0
    var insert = 25.0
    var update = 15.0

    var total: Double { max(select + insert + update, 0.0001) }
    func percent(_ value: Double) -> Int { Int((value * 100 / total).rounded()) }
}

struct Gtid {
    var domains: [Int: UInt64] = [:]

    init(_ text: String) {
        for part in text.split(separator: ",") {
            let f = part.trimmingCharacters(in: .whitespaces).split(separator: "-")
            if f.count == 3, let d = Int(f[0]), let s = UInt64(f[2]) { domains[d] = s }
        }
    }

    func behind(_ other: Gtid) -> Int {
        var gap: UInt64 = 0
        for (d, seq) in other.domains where seq > (domains[d] ?? 0) {
            gap += seq - (domains[d] ?? 0)
        }
        return Int(gap)
    }
}

struct SiteState: Identifiable {
    let id: SiteID
    var enabled = false
    var rate = 10.0
    var mix = Mix()
    var qps = 0
    var errors = 0
    var total = 0
    var state = "Arrêté"
    var lastError: String?
    var gtid = "—"
    var history: [Int] = []
}

struct ReplRow: Identifiable {
    var id: SiteID
    var source: String
    var lag: Int?
    var io: String
    var sql: String
    var gtid: String
    var gtidGap: Int?
    var error: String?
}

struct CorrCell {
    var origins: [String: Int] = [:]
    var error: String?
    var total: Int { origins.values.reduce(0, +) }
}

struct LogLine: Identifiable {
    let id = UUID()
    let time = Date()
    let site: SiteID?
    let text: String
    let isError: Bool
}
