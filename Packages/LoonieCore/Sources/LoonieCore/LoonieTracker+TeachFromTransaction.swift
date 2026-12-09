import GRDB

extension LoonieTracker {
    /// A new Rule filled in from a transaction ("Create a Rule from this…",
    /// "Do the same for every <merchant>?"): it matches the transaction's
    /// cleaned merchant name (what merchant-name conditions see, before any
    /// rename) and sets its Category, unless that is Uncategorized, which is
    /// left for the user to pick. Named like "Costco is Groceries". Nothing
    /// is saved; open it in the Rule editor, then `addRule(_:)`.
    public func ruleDraft(fromTransaction id: String) throws -> RuleDraft {
        try database.read { db in
            guard let row = try Row.fetchOne(db, sql: """
                SELECT t.normalized_merchant, c.id AS c_id, c.name AS c_name
                FROM transactions t
                JOIN categories c ON c.id = COALESCE(t.category_id, ?)
                WHERE t.id = ?
                """, arguments: [Category.uncategorizedID, id]) else {
                throw HandEditError.unknownTransaction(id)
            }
            return Self.teachingDraft(merchant: row["normalized_merchant"],
                                      category: Self.proposable(id: row["c_id"], name: row["c_name"]))
        }
    }

    /// A new Rule for a merchant (Create Rule… on a merchant no Rule
    /// matches), filled in the same way: it matches `merchantName` (as
    /// `UnmatchedMerchant` gives it) and sets the Category its transactions
    /// have most often, leaving out Uncategorized; most recent wins a tie.
    public func ruleDraft(forMerchant merchantName: String) throws -> RuleDraft {
        try database.read { db in
            let row = try Row.fetchOne(db, sql: """
                SELECT c.id AS c_id, c.name AS c_name
                FROM transactions t
                JOIN categories c ON c.id = t.category_id
                WHERE t.normalized_merchant = ? AND c.id <> ?
                GROUP BY c.id
                ORDER BY COUNT(*) DESC, MAX(t.txn_date) DESC, c.name
                LIMIT 1
                """, arguments: [merchantName, Category.uncategorizedID])
            return Self.teachingDraft(merchant: merchantName,
                                      category: row.flatMap { Self.proposable(id: $0["c_id"], name: $0["c_name"]) })
        }
    }

    // MARK: Helpers

    private static func proposable(id: String, name: String) -> (id: String, name: String)? {
        id == Category.uncategorizedID ? nil : (id, name)
    }

    private static func teachingDraft(merchant: String, category: (id: String, name: String)?) -> RuleDraft {
        RuleDraft(
            name: category.map { "\(merchant) is \($0.name)" } ?? merchant,
            conditions: [.merchantName(.isAnyOf([merchant]))],
            actions: RuleActions(categoryID: category?.id)
        )
    }
}
