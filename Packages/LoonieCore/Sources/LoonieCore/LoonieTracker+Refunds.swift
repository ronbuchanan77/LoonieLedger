import GRDB
import StatementReader

/// The other side of a Refund match: the purchase a Refund is matched to, or
/// a Refund matched to a purchase.
public struct RefundLink: Hashable, Sendable {
    public var transactionID: String
    public var date: CalendarDate
    public var merchantName: String
    /// Positive CAD cents: the purchase's amount, or the amount refunded.
    public var amountCents: Int
    /// The user chose this match (Change match); matching never recomputes it.
    public var isSetByHand: Bool

    public init(transactionID: String, date: CalendarDate, merchantName: String, amountCents: Int, isSetByHand: Bool) {
        self.transactionID = transactionID
        self.date = date
        self.merchantName = merchantName
        self.amountCents = amountCents
        self.isSetByHand = isSetByHand
    }
}

/// How a Refund, or a purchase with Refunds, is matched.
public enum RefundStatus: Hashable, Sendable {
    /// A Refund counted in this purchase's month and Category.
    case matched(to: RefundLink)
    /// A Refund with no matching purchase: an Unmatched Refund to-do. It
    /// counts in its own month and Category.
    case unmatched
    /// A Refund the user said is not a refund for its purchase (Not a refund
    /// for this). It counts in its own month and Category, matching leaves it
    /// alone, and it is not a to-do.
    case unmatchedByHand
    /// A purchase with Refunds matched to it, oldest first ("Refunded $200 on Apr 3").
    case refunded(by: [RefundLink])
}

/// Why Change match was refused.
public enum RefundMatchError: Error, Hashable, Sendable {
    /// Only a Refund can be matched (not Cash Back, a payment or a purchase).
    case notARefund
    /// A Refund can only be matched to a purchase.
    case notAPurchase
    case differentCreditCard
    case purchaseAfterRefund
    /// The purchase has less left unrefunded than the Refund.
    case moreThanThePurchase
}

/// Refunds an import matched to purchases in months before their own, which
/// changed those months' Spend: one entry per month and Category.
public struct EarlierMonthRefunds: Hashable, Sendable {
    /// The purchases' month.
    public var month: StatementMonth
    /// The purchases' Category, where the Refunds count.
    public var category: Category
    public var refundCount: Int
    /// Negative CAD cents: how much Spend went down in that month and Category.
    public var amountCents: Int

    public init(month: StatementMonth, category: Category, refundCount: Int, amountCents: Int) {
        self.month = month
        self.category = category
        self.refundCount = refundCount
        self.amountCents = amountCents
    }
}

extension LoonieTracker {
    // MARK: Queries

    /// How a transaction takes part in Refund matching: a Refund's match, a
    /// purchase's Refunds, or nil (a purchase with no Refunds, a card
    /// payment, Cash Back).
    public func refundStatus(forTransaction id: String) throws -> RefundStatus? {
        try database.read { db in
            try Self.requireTransactions([id], in: db)
            let row = try Row.fetchOne(db, sql: """
                SELECT kind, refund_of_transaction_id, refund_match_is_manual FROM transactions WHERE id = ?
                """, arguments: [id])!
            switch TransactionKind(rawValue: row["kind"]) {
            case .refund:
                guard let purchaseID: String = row["refund_of_transaction_id"] else {
                    return row["refund_match_is_manual"] ? .unmatchedByHand : .unmatched
                }
                let purchase = try Row.fetchOne(db, sql: """
                    SELECT id, txn_date, merchant_name, amount_cents, ? AS manual FROM transactions WHERE id = ?
                    """, arguments: [row["refund_match_is_manual"] as Bool, purchaseID])!
                return .matched(to: Self.link(purchase))
            case .purchase:
                let refunds = try Row.fetchAll(db, sql: """
                    SELECT id, txn_date, merchant_name, amount_cents, refund_match_is_manual AS manual
                    FROM transactions WHERE refund_of_transaction_id = ?
                    ORDER BY txn_date, statement_position
                    """, arguments: [id])
                return refunds.isEmpty ? nil : .refunded(by: refunds.map(Self.link))
            default:
                return nil
            }
        }
    }

    /// The Unmatched Refund to-do: Refunds no purchase was found for (and
    /// the user hasn't said Not a refund for this), newest first.
    public func unmatchedRefunds() throws -> [TransactionListItem] {
        let ids = try database.read { db in
            Set(try String.fetchAll(db, sql: """
                SELECT id FROM transactions
                WHERE kind = 'refund' AND refund_of_transaction_id IS NULL AND refund_match_is_manual = 0
                """))
        }
        return try transactions().filter { ids.contains($0.id) }
    }

    /// The purchases a Refund could be matched to by hand (Change match):
    /// on the same Credit Card, dated on or before it, with at least its
    /// amount left unrefunded. Same merchant first, then newest first.
    public func refundMatchCandidates(forRefund id: String, limit: Int = 100) throws -> [TransactionListItem] {
        try database.read { db in
            let refund = try Self.requireRefund(id, in: db)
            let ids = try String.fetchAll(db, sql: """
                SELECT p.id FROM transactions p
                WHERE p.kind = 'purchase' AND p.account_id = ? AND p.txn_date <= ?
                  AND p.amount_cents - \(Self.refundedSQL(purchase: "p", leavingOut: "?")) >= ?
                ORDER BY p.normalized_merchant IS ? DESC, p.txn_date DESC, p.statement_position DESC
                LIMIT ?
                """, arguments: [refund.accountID, refund.date.iso, id, refund.amountCents, refund.merchant, limit])
            let items = Dictionary(try Self.listItems(in: db).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            return ids.compactMap { items[$0] }
        }
    }

    // MARK: Change match and Not a refund for this

    /// Change match: matches a Refund to a purchase by hand. The choice is
    /// kept: matching and Rule re-runs never change it.
    public func matchRefund(_ refundID: String, toPurchase purchaseID: String) throws {
        try database.write { db in
            let refund = try Self.requireRefund(refundID, in: db)
            try Self.requireTransactions([purchaseID], in: db)
            let purchase = try Row.fetchOne(db, sql: """
                SELECT p.kind, p.account_id, p.txn_date,
                       p.amount_cents - \(Self.refundedSQL(purchase: "p", leavingOut: "?")) AS remaining
                FROM transactions p WHERE p.id = ?
                """, arguments: [refundID, purchaseID])!
            guard (purchase["kind"] as String) == TransactionKind.purchase.rawValue else { throw RefundMatchError.notAPurchase }
            guard (purchase["account_id"] as String) == refund.accountID else { throw RefundMatchError.differentCreditCard }
            guard (purchase["txn_date"] as String) <= refund.date.iso else { throw RefundMatchError.purchaseAfterRefund }
            guard (purchase["remaining"] as Int) >= refund.amountCents else { throw RefundMatchError.moreThanThePurchase }
            try Self.setRefundMatch(refundID, to: purchaseID, in: db)
        }
    }

    /// Not a refund for this: unmatches a Refund by hand. It then counts in
    /// its own month and Category, matching never matches it again, and it
    /// is not an Unmatched Refund to-do. Change match can still match it.
    public func unmatchRefund(_ refundID: String) throws {
        try database.write { db in
            _ = try Self.requireRefund(refundID, in: db)
            try Self.setRefundMatch(refundID, to: nil, in: db)
        }
    }

    // MARK: - Internal to the Core

    /// Matches every Refund on the Credit Card that is unmatched and not set
    /// by hand (the ones just imported, and any still waiting for their
    /// purchase). Runs on import, after Rules.
    static func matchRefunds(onAccount accountID: String, in db: Database) throws {
        let purchases = try Row.fetchAll(db, sql: """
            SELECT p.id, p.normalized_merchant, p.txn_date, p.statement_position, p.amount_cents,
                   \(refundedSQL(purchase: "p")) AS refunded
            FROM transactions p WHERE p.kind = 'purchase' AND p.account_id = ?
            """, arguments: [accountID]).map { row in
            RefundMatcher.Purchase(
                id: row["id"], accountID: accountID, merchant: row["normalized_merchant"] ?? "",
                date: CalendarDate(iso: row["txn_date"])!, position: row["statement_position"],
                amountCents: row["amount_cents"], refundedCents: row["refunded"]
            )
        }
        let refunds = try Row.fetchAll(db, sql: """
            SELECT id, normalized_merchant, txn_date, statement_position, amount_cents FROM transactions
            WHERE kind = 'refund' AND account_id = ? AND refund_of_transaction_id IS NULL AND refund_match_is_manual = 0
            """, arguments: [accountID]).map { row in
            RefundMatcher.Refund(
                id: row["id"], accountID: accountID, merchant: row["normalized_merchant"] ?? "",
                date: CalendarDate(iso: row["txn_date"])!, position: row["statement_position"],
                amountCents: -(row["amount_cents"] as Int)
            )
        }
        guard !refunds.isEmpty else { return }
        var matcher = RefundMatcher(purchases: purchases)
        let matches = matcher.match(refunds)
        for (refundID, purchaseID) in matches {
            try db.execute(sql: "UPDATE transactions SET refund_of_transaction_id = ? WHERE id = ?",
                           arguments: [purchaseID, refundID])
        }
        // A Refund of an Excluded purchase is Excluded too.
        try inheritPurchaseExclusions(in: db, transactionIDs: Array(matches.keys))
    }

    /// The Refunds a Statement brought in that count in an earlier month than
    /// their own, because they were matched to a purchase in that month.
    static func earlierMonthRefunds(statementID: String, in db: Database) throws -> [EarlierMonthRefunds] {
        let categories = Dictionary(
            try Row.fetchAll(db, sql: "SELECT * FROM categories").map { (($0["id"] as String), Category(row: $0)) },
            uniquingKeysWith: { first, _ in first }
        )
        return try Row.fetchAll(db, sql: """
            SELECT \(Spend.monthSQL(alias: "r")) AS month, \(Spend.categorySQL(alias: "r")) AS category_id,
                   COUNT(*) AS n, SUM(r.amount_cents) AS total
            FROM transactions r
            WHERE r.statement_id = ? AND r.refund_of_transaction_id IS NOT NULL AND \(Spend.countsSQL(alias: "r"))
              AND \(Spend.monthSQL(alias: "r")) < substr(r.txn_date, 1, 7)
            GROUP BY month, category_id ORDER BY month, total
            """, arguments: [statementID]).compactMap { row in
            guard let month = StatementMonth(iso: row["month"]),
                  let category = categories[row["category_id"]] ?? categories[Category.uncategorizedID] else { return nil }
            return EarlierMonthRefunds(month: month, category: category, refundCount: row["n"], amountCents: row["total"])
        }
    }

    /// Before a Statement is removed: unmatches the Refunds on other
    /// Statements matched to its purchases (a hand match too, since its
    /// purchase is going), and returns them so they can be matched again
    /// once it is gone (see `rematchRefunds(_:in:)`).
    static func releaseRefunds(ofStatement statementID: String, in db: Database) throws -> [String] {
        let ids = try String.fetchAll(db, sql: """
            SELECT r.id FROM transactions r JOIN transactions p ON p.id = r.refund_of_transaction_id
            WHERE p.statement_id = ?1 AND r.statement_id != ?1
            """, arguments: [statementID])
        try updateTransactions(ids, set: "refund_of_transaction_id = NULL, refund_match_is_manual = 0", [], in: db)
        return ids
    }

    /// Matches released Refunds again and puts their exclusions back to what
    /// the Rules say.
    static func rematchRefunds(_ ids: [String], in db: Database) throws {
        guard !ids.isEmpty else { return }
        let accounts = try String.fetchAll(db, sql: """
            SELECT DISTINCT account_id FROM transactions WHERE id IN (\(databaseQuestionMarks(count: ids.count)))
            """, arguments: StatementArguments(ids))
        try applyRules(in: db, transactionIDs: ids)
        for account in accounts { try matchRefunds(onAccount: account, in: db) }
    }

    /// A matched Refund of an Excluded purchase is Excluded too, with the
    /// purchase's reason and note (story 36), unless the user Excluded the
    /// Refund itself, which keeps their reason. Its exclusion is not a Rule's
    /// (`exclusion_rule_id` is cleared): it is listed as Excluded with its
    /// purchase. A Refund put back by hand is Excluded with its purchase all
    /// the same, so it never lowers Spend for an Excluded purchase; Put back
    /// on it puts the purchase back too (see `putBack(transactions:)`). It
    /// follows the purchase: put the purchase back, or unmatch the Refund,
    /// and the Refund is back to what the Rules say.
    ///
    /// Called after Rules run (over one Statement, some transactions, or all)
    /// for the matched Refunds that run touched, on either side.
    static func inheritPurchaseExclusions(in db: Database, statementID: String? = nil, transactionIDs: [String]? = nil) throws {
        var sql = "SELECT r.id FROM transactions r JOIN transactions p ON p.id = r.refund_of_transaction_id"
        var arguments: StatementArguments = []
        if let statementID {
            sql += " WHERE r.statement_id = ?1 OR p.statement_id = ?1"
            arguments = [statementID]
        } else if let transactionIDs {
            guard !transactionIDs.isEmpty else { return }
            let marks = databaseQuestionMarks(count: transactionIDs.count)
            sql += " WHERE r.id IN (\(marks)) OR p.id IN (\(marks))"
            arguments = StatementArguments(transactionIDs + transactionIDs)
        }
        let refundIDs = try String.fetchAll(db, sql: sql, arguments: arguments)
        guard !refundIDs.isEmpty else { return }
        if statementID != nil || transactionIDs != nil {
            // Back to what the Rules say first, in case the purchase was put back.
            try runRules(on: ruleInputRows(in: db, transactionIDs: refundIDs), in: db)
        }
        let purchase = "(SELECT p.%@ FROM transactions p WHERE p.id = transactions.refund_of_transaction_id)"
        func from(_ column: String) -> String { purchase.replacingOccurrences(of: "%@", with: column) }
        try db.execute(sql: """
            UPDATE transactions SET is_excluded = 1, exclusion_reason = \(from("exclusion_reason")),
                exclusion_note = \(from("exclusion_note")), exclusion_rule_id = NULL
            WHERE id IN (\(databaseQuestionMarks(count: refundIDs.count)))
              AND manual_exclusion_reason IS NULL AND \(from("is_excluded")) = 1
            """, arguments: StatementArguments(refundIDs))
    }

    /// An SQL expression: the id of the purchase `t` is Excluded with (a
    /// matched Refund of an Excluded purchase that the user did not Exclude
    /// by hand), or NULL. Mirrors `inheritPurchaseExclusions`.
    static func excludedWithPurchaseSQL(alias t: String = "t") -> String {
        """
        (CASE WHEN \(t).refund_of_transaction_id IS NOT NULL AND \(t).manual_exclusion_reason IS NULL
              AND (SELECT p.is_excluded FROM transactions p WHERE p.id = \(t).refund_of_transaction_id) = 1
         THEN \(t).refund_of_transaction_id END)
        """
    }

    // MARK: Helpers

    private struct StoredRefund {
        var accountID: String
        var merchant: String?
        var date: CalendarDate
        /// Positive CAD cents.
        var amountCents: Int
    }

    private static func requireRefund(_ id: String, in db: Database) throws -> StoredRefund {
        try requireTransactions([id], in: db)
        let row = try Row.fetchOne(db, sql: """
            SELECT kind, account_id, normalized_merchant, txn_date, amount_cents FROM transactions WHERE id = ?
            """, arguments: [id])!
        guard (row["kind"] as String) == TransactionKind.refund.rawValue else { throw RefundMatchError.notARefund }
        return StoredRefund(accountID: row["account_id"], merchant: row["normalized_merchant"],
                            date: CalendarDate(iso: row["txn_date"])!, amountCents: -(row["amount_cents"] as Int))
    }

    /// Stores a hand match (or unmatch) and re-sorts the Refund, so it
    /// inherits, or stops inheriting, its purchase's exclusion.
    private static func setRefundMatch(_ refundID: String, to purchaseID: String?, in db: Database) throws {
        try updateTransactions([refundID], set: "refund_of_transaction_id = ?, refund_match_is_manual = 1",
                               [purchaseID], in: db)
        try applyRules(in: db, transactionIDs: [refundID])
    }

    /// An SQL expression: positive CAD cents refunded so far on `purchase`
    /// by its matched Refunds, leaving out the Refund whose id is bound to
    /// `leavingOut` (for re-matching it).
    private static func refundedSQL(purchase p: String, leavingOut placeholder: String = "NULL") -> String {
        """
        COALESCE((SELECT -SUM(r.amount_cents) FROM transactions r
                  WHERE r.refund_of_transaction_id = \(p).id AND r.id IS NOT \(placeholder)), 0)
        """
    }

    private static func link(_ row: Row) -> RefundLink {
        RefundLink(transactionID: row["id"], date: CalendarDate(iso: row["txn_date"])!,
                   merchantName: row["merchant_name"], amountCents: abs(row["amount_cents"] as Int),
                   isSetByHand: row["manual"])
    }
}
