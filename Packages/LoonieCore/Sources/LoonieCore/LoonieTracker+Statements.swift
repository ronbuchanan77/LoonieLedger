import Foundation
import GRDB
import StatementReader

/// One row of the All Statements list.
public struct StatementListItem: Identifiable, Hashable, Sendable {
    public var id: String
    public var account: Account
    public var periodStart: CalendarDate
    public var periodEnd: CalendarDate
    public var statementMonth: StatementMonth
    public var fileName: String
    /// Transactions this Statement brought in (not those another Statement
    /// already had).
    public var transactionCount: Int
    /// Of those, how many another Statement also printed: Remove keeps them.
    public var sharedTransactionCount: Int
    /// Spend of those transactions, in CAD cents.
    public var spendCents: Int
    public var importedAt: Date
}

/// Which Statement Months are loaded for each Account.
public struct StatementCoverage: Hashable, Sendable {
    /// Oldest first.
    public var months: [StatementMonth]
    /// One row per Account with at least one Statement, by name.
    public var accounts: [AccountCoverage]

    public init(months: [StatementMonth], accounts: [AccountCoverage]) {
        self.months = months
        self.accounts = accounts
    }

    /// How many Account-months have no Statement.
    public var missingCount: Int {
        accounts.reduce(0) { $0 + $1.cells.filter(\.isMissing).count }
    }
}

public struct AccountCoverage: Identifiable, Hashable, Sendable {
    public var account: Account
    /// One per month in `StatementCoverage.months`, in the same order.
    public var cells: [CoverageCell]

    public var id: String { account.id }
}

public struct CoverageCell: Hashable, Sendable {
    public var month: StatementMonth
    /// Statements loaded for this Account and month (usually 0 or 1).
    public var statementCount: Int
    public var transactionCount: Int

    public var isMissing: Bool { statementCount == 0 }
}

extension LoonieTracker {
    /// Every Statement, newest Statement Month first.
    public func statements() throws -> [StatementListItem] {
        try database.read { db in
            try Row.fetchAll(db, sql: """
                SELECT s.id, s.period_start, s.period_end, s.statement_month, s.file_name, s.imported_at,
                       a.id AS account_id, a.name AS account_name, a.account_type, a.last_four,
                       COUNT(t.id) AS transaction_count,
                       COUNT(CASE WHEN EXISTS (SELECT 1 FROM statement_fingerprints f
                                               WHERE f.fingerprint = t.import_fingerprint AND f.statement_id != s.id)
                                  THEN 1 END) AS shared_transaction_count,
                       \(Spend.sumSQL()) AS spend_cents
                FROM statements s
                JOIN accounts a ON a.id = s.account_id
                LEFT JOIN transactions t ON t.statement_id = s.id
                GROUP BY s.id
                ORDER BY s.statement_month DESC, a.name, s.period_start DESC, s.imported_at DESC
                """
            ).map { row in
                StatementListItem(
                    id: row["id"],
                    account: Self.account(from: row),
                    periodStart: CalendarDate(iso: row["period_start"])!,
                    periodEnd: CalendarDate(iso: row["period_end"])!,
                    statementMonth: StatementMonth(iso: row["statement_month"])!,
                    fileName: row["file_name"],
                    transactionCount: row["transaction_count"],
                    sharedTransactionCount: row["shared_transaction_count"],
                    spendCents: row["spend_cents"],
                    importedAt: row["imported_at"]
                )
            }
        }
    }

    /// Removes a Statement and the transactions it brought in that no other
    /// Statement printed. One that an overlapping Statement also printed is
    /// kept, with everything set on it, and moves to that Statement (the
    /// first imported, if several). The same file can then be imported again.
    public func removeStatement(id: String) throws {
        try database.write { db in
            let kept = try Self.moveSharedTransactions(offStatement: id, in: db)
            let releasedRefunds = try Self.releaseRefunds(ofStatement: id, in: db)
            try db.execute(sql: "DELETE FROM transactions WHERE statement_id = ?", arguments: [id])
            try db.execute(sql: "DELETE FROM statements WHERE id = ?", arguments: [id])
            // Their Statement was imported at another time, which a "future
            // Statements only" Rule looks at.
            try Self.applyRules(in: db, transactionIDs: kept)
            try Self.rematchRefunds(releasedRefunds, in: db)
        }
    }

    /// Moves each transaction of `statementID` that another Statement also
    /// printed onto that Statement, and returns their ids.
    private static func moveSharedTransactions(offStatement statementID: String, in db: Database) throws -> [String] {
        let moves = try Row.fetchAll(db, sql: """
            SELECT t.id,
                   (SELECT f.statement_id FROM statement_fingerprints f JOIN statements s ON s.id = f.statement_id
                    WHERE f.fingerprint = t.import_fingerprint AND f.statement_id != ?1
                    ORDER BY s.import_sequence, s.imported_at, s.id LIMIT 1) AS to_statement
            FROM transactions t
            WHERE t.statement_id = ?1 AND t.import_fingerprint IS NOT NULL
            """, arguments: [statementID]
        ).compactMap { row -> (id: String, to: String)? in
            guard let to: String = row["to_statement"] else { return nil }
            return (row["id"], to)
        }
        for move in moves {
            try db.execute(sql: """
                UPDATE transactions SET statement_id = ?1,
                    statement_position = (SELECT statement_position FROM statement_fingerprints
                                          WHERE statement_id = ?1 AND fingerprint = transactions.import_fingerprint)
                WHERE id = ?2
                """, arguments: [move.to, move.id])
        }
        return moves.map(\.id)
    }

    /// Which Statement Months are loaded for each Account, for the `months`
    /// months up to and including `lastMonth`.
    public func statementCoverage(months count: Int = 12, endingWith lastMonth: StatementMonth) throws -> StatementCoverage {
        let months = (0..<count).reversed().map { lastMonth.adding(months: -$0) }
        return try database.read { db in
            let accounts = try Row.fetchAll(db, sql: """
                SELECT DISTINCT a.id AS account_id, a.name AS account_name, a.account_type, a.last_four
                FROM accounts a
                JOIN statements s ON s.account_id = a.id
                ORDER BY a.name, a.last_four
                """
            ).map(Self.account(from:))

            var loaded: [String: (statements: Int, transactions: Int)] = [:]
            for row in try Row.fetchAll(db, sql: """
                SELECT s.account_id, s.statement_month,
                       COUNT(DISTINCT s.id) AS statement_count, COUNT(t.id) AS transaction_count
                FROM statements s
                LEFT JOIN transactions t ON t.statement_id = s.id
                WHERE s.statement_month BETWEEN ? AND ?
                GROUP BY s.account_id, s.statement_month
                """, arguments: [months.first?.iso, months.last?.iso]
            ) {
                let key = "\(row["account_id"] as String) \(row["statement_month"] as String)"
                loaded[key] = (row["statement_count"], row["transaction_count"])
            }

            return StatementCoverage(months: months, accounts: accounts.map { account in
                AccountCoverage(account: account, cells: months.map { month in
                    let found = loaded["\(account.id) \(month.iso)"]
                    return CoverageCell(month: month, statementCount: found?.statements ?? 0, transactionCount: found?.transactions ?? 0)
                })
            })
        }
    }

    private static func account(from row: Row) -> Account {
        Account(
            id: row["account_id"],
            name: row["account_name"],
            kind: AccountKind(rawValue: row["account_type"]) ?? .bank,
            lastFour: row["last_four"]
        )
    }
}

extension StatementMonth {
    /// The Statement Month `months` months later (earlier if negative).
    public func adding(months: Int) -> StatementMonth {
        let index = year * 12 + (month - 1) + months
        return StatementMonth(year: index / 12, month: index % 12 + 1)
    }

    /// The month `date` falls in, in the user's time zone.
    public static func containing(_ date: Date, calendar: Calendar = .current) -> StatementMonth {
        let parts = calendar.dateComponents([.year, .month], from: date)
        return StatementMonth(year: parts.year!, month: parts.month!)
    }
}
