import GRDB

extension Migration {
    /// A note the user can add to any transaction (LoonieLedger.md §4
    /// `notes`). Like every hand edit, Rule re-runs never touch it.
    static let v6TransactionNotes = Migration(identifier: "v6_transaction_notes") { db in
        try db.execute(sql: "ALTER TABLE transactions ADD COLUMN notes TEXT")
    }
}
