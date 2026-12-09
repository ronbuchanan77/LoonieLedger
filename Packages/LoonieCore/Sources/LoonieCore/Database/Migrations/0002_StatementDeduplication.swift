import GRDB

extension Migration {
    /// Gives every transaction an `import_fingerprint` (see
    /// `TransactionFingerprint`) so an overlapping Statement adds only
    /// transactions not already stored. Transactions imported before this
    /// migration are fingerprinted here; if an earlier overlapping import
    /// already stored one twice, the later copy is left without a fingerprint.
    static let v2StatementDeduplication = Migration(identifier: "v2_statement_deduplication") { db in
        try db.execute(sql: "ALTER TABLE transactions ADD COLUMN import_fingerprint TEXT")

        let rows = try Row.fetchAll(db, sql: """
            SELECT t.id, t.statement_id, t.account_id, t.txn_date, t.amount_cents, t.raw_description
            FROM transactions t
            JOIN statements s ON s.id = t.statement_id
            ORDER BY s.imported_at, s.id, t.statement_position
            """)
        var counters: [String: TransactionFingerprint.Counter] = [:]
        var seen: Set<String> = []
        for row in rows {
            let statementID: String = row["statement_id"]
            let key = TransactionFingerprint.Key(
                accountID: row["account_id"], dateISO: row["txn_date"],
                amountCents: row["amount_cents"], rawDescription: row["raw_description"]
            )
            let fingerprint = counters[statementID, default: .init()].next(key)
            guard seen.insert(fingerprint).inserted else { continue }
            try db.execute(
                sql: "UPDATE transactions SET import_fingerprint = ? WHERE id = ?",
                arguments: [fingerprint, row["id"] as String]
            )
        }

        try db.execute(sql: "CREATE UNIQUE INDEX transactions_by_fingerprint ON transactions (import_fingerprint)")
    }
}
