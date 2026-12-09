import GRDB

/// A merchant no Rule matches yet: the to-do list for new Rules.
public struct UnmatchedMerchant: Identifiable, Hashable, Sendable {
    /// The cleaned merchant name, as merchant-name conditions see it.
    public var merchantName: String
    public var transactionCount: Int
    /// Spend from these transactions, CAD cents.
    public var spendCents: Int
    /// One of its transactions, e.g. to pre-fill a new Rule from it (#17).
    public var exampleTransactionID: String

    public var id: String { merchantName }
}

extension LoonieTracker {
    /// Merchants with transactions that no Rule matched, most transactions
    /// first (then largest Spend).
    public func unmatchedMerchants() throws -> [UnmatchedMerchant] {
        try database.read { db in
            try Row.fetchAll(db, sql: """
                SELECT t.normalized_merchant, COUNT(*) AS n, \(Spend.sumSQL(alias: "t")) AS spend, MAX(t.id) AS example
                FROM transactions t
                WHERE t.matched_rule_ids_json = '[]'
                GROUP BY t.normalized_merchant
                ORDER BY n DESC, spend DESC, t.normalized_merchant
                """).map { row in
                UnmatchedMerchant(merchantName: row["normalized_merchant"], transactionCount: row["n"],
                                  spendCents: row["spend"], exampleTransactionID: row["example"])
            }
        }
    }
}
