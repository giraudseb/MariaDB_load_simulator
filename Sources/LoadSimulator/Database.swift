import Foundation
import MySQLNIO
import NIOCore
import NIOPosix

enum DBGroup {
    static let shared = MultiThreadedEventLoopGroup(numberOfThreads: 2)
}

final class DB: @unchecked Sendable {
    private let conn: MySQLConnection

    private init(conn: MySQLConnection) { self.conn = conn }

    static func connect(host: String, port: Int, credentials: Credentials, database: String) async throws -> DB {
        let address = try SocketAddress.makeAddressResolvingHost(host, port: port)
        let c = try await MySQLConnection.connect(
            to: address,
            username: credentials.user,
            database: database,
            password: credentials.password,
            tlsConfiguration: nil,
            on: DBGroup.shared.next()
        ).get()
        return DB(conn: c)
    }

    static func use<T>(host: String, port: Int, credentials: Credentials, database: String,
                       _ body: (DB) async throws -> T) async throws -> T {
        let db = try await connect(host: host, port: port, credentials: credentials, database: database)
        do {
            let result = try await body(db)
            await db.close()
            return result
        } catch {
            await db.close()
            throw error
        }
    }

    @discardableResult
    func run(_ sql: String, _ binds: [MySQLData] = []) async throws -> [MySQLRow] {
        try await conn.query(sql, binds).get()
    }

    func simple(_ sql: String) async throws -> [MySQLRow] {
        try await conn.simpleQuery(sql).get()
    }

    func close() async {
        try? await conn.close().get()
    }

    static func describe(_ error: Error) -> String {
        let text = String(describing: error)
        return text.count > 180 ? String(text.prefix(180)) + "…" : text
    }

    static func createStatements(for site: SiteID) -> [String] {
        var sql = [
            "CREATE TABLE IF NOT EXISTS \(site.dataTable) (id BIGINT AUTO_INCREMENT PRIMARY KEY, label VARCHAR(40), amount DECIMAL(10,2), status VARCHAR(12), created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP, origin_site VARCHAR(4), origin_server INT, run_id VARCHAR(12), seq BIGINT) ENGINE=InnoDB"
        ]
        if site == .dc1 {
            sql.append("CREATE TABLE IF NOT EXISTS \(SiteID.centralTable) (origin_site VARCHAR(4) NOT NULL, run_id VARCHAR(12) NOT NULL, seq BIGINT NOT NULL, origin_server INT, label VARCHAR(40), created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP, PRIMARY KEY (origin_site, run_id, seq)) ENGINE=InnoDB")
        }
        return sql
    }
}
