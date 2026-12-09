import GRDB

extension Migration {
    /// Which purchase each Refund is matched to (LoonieLedger.md §3.2, §4).
    /// NULL is unmatched. `refund_match_is_manual` marks the user's Change
    /// match or Not a refund for this, which matching never recomputes.
    static let v9RefundMatches = Migration(identifier: "v9_refund_matches") { db in
        try db.execute(sql: """
            ALTER TABLE transactions ADD COLUMN refund_of_transaction_id TEXT
                REFERENCES transactions(id) ON DELETE SET NULL;
            ALTER TABLE transactions ADD COLUMN refund_match_is_manual BOOLEAN NOT NULL DEFAULT 0;
            CREATE INDEX transactions_by_refunded_purchase ON transactions (refund_of_transaction_id);
            """)
    }
}
