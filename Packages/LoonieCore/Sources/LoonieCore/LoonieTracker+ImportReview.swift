import GRDB

/// What one import added, for reviewing right after it.
public struct ImportReview: Hashable, Sendable {
    public var statementID: String
    /// Only the transactions this Statement added, not overlapping ones an
    /// earlier Statement already brought in. Newest first; one a Rule
    /// Excluded has its `exclusion`, naming the Rule.
    public var transactions: [TransactionListItem]
    /// How many of `transactions` are Uncategorized: the ones
    /// `TransactionFilter(show: .uncategorized, statementID:)` lists.
    public var uncategorizedCount: Int
}

extension LoonieTracker {
    /// The transactions the Statement `id` added, for review after its
    /// import. Exclude ticked ones with `exclude(transactions:reason:note:)`.
    /// An unknown (or removed) Statement has nothing to review.
    public func importReview(forStatement id: String) throws -> ImportReview {
        let transactions = try transactions(matching: TransactionFilter(statementID: id))
        return ImportReview(
            statementID: id,
            transactions: transactions,
            uncategorizedCount: transactions.count { $0.category.id == Category.uncategorizedID }
        )
    }

    /// What a batch of imports added, one review per Statement in the order
    /// given (the import order). Statements that added nothing new, or that
    /// are unknown, are left out, so an empty result means nothing to review.
    public func importReview(forStatements ids: [String]) throws -> [ImportReview] {
        try ids.map { try importReview(forStatement: $0) }.filter { !$0.transactions.isEmpty }
    }

    /// The ids of the transactions the Statement `id` added.
    static func transactionIDs(addedByStatement id: String, in db: Database) throws -> Set<String> {
        Set(try String.fetchAll(db, sql: "SELECT id FROM transactions WHERE statement_id = ?", arguments: [id]))
    }
}
