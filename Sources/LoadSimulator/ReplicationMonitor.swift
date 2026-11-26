import Foundation
import MySQLNIO

struct ProbeLink {
    var name: String
    var source: String
    var lag: Int?
    var io: String
    var sql: String
    var error: String?
}

struct ProbeResult {
    var gtid: String?
    var links: [ProbeLink]
    var error: String?
}

enum ReplicationMonitor {
    static func probe(host: String, port: Int, credentials: Credentials, database: String) async -> ProbeResult {
        do {
            let db = try await DB.connect(host: host, port: port, credentials: credentials, database: database)
            defer { Task { await db.close() } }
            let gtidRows = try await db.simple("SELECT @@gtid_current_pos AS g")
            let gtid = gtidRows.first?.column("g")?.string
            var links: [ProbeLink] = []
            do {
                let rows = try await db.simple("SHOW ALL SLAVES STATUS")
                for row in rows {
                    let masterHost = row.column("Master_Host")?.string ?? "?"
                    let masterPort = row.column("Master_Port")?.int ?? 0
                    let ioErr = row.column("Last_IO_Error")?.string ?? ""
                    let sqlErr = row.column("Last_SQL_Error")?.string ?? ""
                    links.append(ProbeLink(
                        name: row.column("Connection_name")?.string ?? "",
                        source: "\(masterHost):\(masterPort)",
                        lag: row.column("Seconds_Behind_Master")?.int,
                        io: row.column("Slave_IO_Running")?.string ?? "?",
                        sql: row.column("Slave_SQL_Running")?.string ?? "?",
                        error: ioErr.isEmpty ? (sqlErr.isEmpty ? nil : sqlErr) : ioErr
                    ))
                }
            } catch {
                return ProbeResult(gtid: gtid, links: [], error: "SHOW ALL SLAVES STATUS : \(DB.describe(error))")
            }
            return ProbeResult(gtid: gtid, links: links, error: nil)
        } catch {
            return ProbeResult(gtid: nil, links: [], error: DB.describe(error))
        }
    }
}
