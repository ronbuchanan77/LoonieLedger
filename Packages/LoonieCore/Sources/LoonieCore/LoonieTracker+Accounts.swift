import GRDB
import StatementReader

extension LoonieTracker {
    /// Every Account with imported Statements, by name.
    public func accounts() throws -> [Account] {
        try database.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM accounts ORDER BY name, last_four").map { row in
                Account(
                    id: row["id"],
                    name: row["name"],
                    kind: AccountKind(rawValue: row["account_type"]) ?? .bank,
                    lastFour: row["last_four"]
                )
            }
        }
    }
}
