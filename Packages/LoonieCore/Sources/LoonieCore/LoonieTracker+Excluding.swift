import GRDB
import StatementReader

/// One month of the Excluded screen.
public struct ExcludedMonth: Hashable, Sendable {
    /// The calendar month of the transactions' own dates.
    public var month: StatementMonth
    /// What Excluding took out of Spend this month, CAD cents.
    public var totalCents: Int
    /// Newest first; each has its `exclusion` (who Excluded it and why).
    public var transactions: [TransactionListItem]
}

/// What Excluding took out of Spend for what is on screen.
public struct ExcludedTotal: Hashable, Sendable {
    /// CAD cents.
    public var cents: Int
    public var transactionCount: Int

    public init(cents: Int, transactionCount: Int) {
        self.cents = cents
        self.transactionCount = transactionCount
    }
}

extension LoonieTracker {
    // MARK: Exclude and Put back

    /// Excludes one transaction by hand (see `exclude(transactions:reason:note:)`).
    public func exclude(transaction id: String, reason: ExclusionReason, note: String? = nil) throws {
        try exclude(transactions: [id], reason: reason, note: note)
    }

    /// Excludes every transaction in `ids` by hand with one reason and note
    /// (a selection, a reviewed import or a work trip). A hand exclusion wins
    /// over any Rule's and no Rule re-run changes it. A blank note is no
    /// note. All or nothing.
    public func exclude(transactions ids: [String], reason: ExclusionReason, note: String? = nil) throws {
        try database.write { db in
            try Self.requireTransactions(ids, in: db)
            try Self.updateTransactions(
                ids,
                set: "manual_exclusion_reason = ?, manual_exclusion_note = ?, is_manually_put_back = 0",
                [reason.rawValue, Self.trimmedOrNil(note)], in: db
            )
            try Self.applyRules(in: db, transactionIDs: ids)
        }
    }

    /// Puts one transaction back into Spend (see `putBack(transactions:)`).
    public func putBack(transaction id: String) throws {
        try putBack(transactions: [id])
    }

    /// Puts every transaction in `ids` back into Spend, whoever Excluded it.
    /// It is kept in Spend by hand, so a Rule's Exclude doesn't take it out
    /// again when Rules re-run; Excluding it by hand later still works.
    /// A matched Refund of an Excluded purchase can't count against that
    /// purchase (story 36), so putting it back puts its purchase back too.
    /// All or nothing.
    public func putBack(transactions ids: [String]) throws {
        try database.write { db in
            try Self.requireTransactions(ids, in: db)
            let purchases = try String.fetchAll(db, sql: """
                SELECT DISTINCT r.refund_of_transaction_id FROM transactions r
                JOIN transactions p ON p.id = r.refund_of_transaction_id
                WHERE r.id IN (\(databaseQuestionMarks(count: ids.count))) AND p.is_excluded = 1
                """, arguments: StatementArguments(ids))
            let ids = ids + purchases.filter { !ids.contains($0) }
            try Self.updateTransactions(
                ids,
                set: "manual_exclusion_reason = NULL, manual_exclusion_note = NULL, is_manually_put_back = 1",
                [], in: db
            )
            try Self.applyRules(in: db, transactionIDs: ids)
        }
    }

    // MARK: Queries

    /// Everything Excluded, by month of the transaction's date, newest month
    /// first.
    public func excludedTransactions() throws -> [ExcludedMonth] {
        let excluded = try transactions().filter { $0.exclusion != nil }
        let totals = try database.read { db in
            Dictionary(
                try Row.fetchAll(db, sql: """
                    SELECT substr(t.txn_date, 1, 7) AS month, SUM(t.amount_cents) AS total
                    FROM transactions t WHERE \(Spend.excludedSQL()) GROUP BY month
                    """).map { ($0["month"] as String, $0["total"] as Int) },
                uniquingKeysWith: { first, _ in first }
            )
        }
        var months: [ExcludedMonth] = []
        for item in excluded {
            let month = StatementMonth(year: item.date.year, month: item.date.month)
            if months.last?.month != month {
                months.append(ExcludedMonth(month: month, totalCents: totals[month.iso] ?? 0, transactions: []))
            }
            months[months.count - 1].transactions.append(item)
        }
        return months
    }

    /// What Excluding took out of Spend in `period`: within one Category, and
    /// one merchant of it, when given (the dashboard's Excluded total).
    public func excludedTotal(in period: SpendPeriod, categoryID: String? = nil, merchant: String? = nil) throws -> ExcludedTotal {
        try database.read { db in
            var sql = """
                SELECT COALESCE(SUM(t.amount_cents), 0) AS total, COUNT(*) AS n FROM transactions t
                WHERE \(Spend.excludedSQL()) AND \(Spend.monthSQL()) BETWEEN ? AND ?
                """
            var arguments: StatementArguments = [period.first.iso, period.last.iso]
            if let categoryID {
                sql += " AND \(Spend.categorySQL()) = ?"
                arguments += [categoryID]
            }
            if let merchant {
                sql += " AND t.merchant_name = ?"
                arguments += [merchant]
            }
            let row = try Row.fetchOne(db, sql: sql, arguments: arguments)
            return ExcludedTotal(cents: row?["total"] ?? 0, transactionCount: row?["n"] ?? 0)
        }
    }
}
