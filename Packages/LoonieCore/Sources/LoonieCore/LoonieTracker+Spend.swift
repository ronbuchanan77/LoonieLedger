import GRDB
import StatementReader

/// The date ranges the Spend dashboard offers.
public enum SpendRange: String, CaseIterable, Identifiable, Hashable, Sendable {
    case thisMonth
    case last3Months
    case last12Months

    public var id: Self { self }

    public var title: String {
        switch self {
        case .thisMonth: "This Month"
        case .last3Months: "Last 3 Months"
        case .last12Months: "Last 12 Months"
        }
    }

    public var monthCount: Int {
        switch self {
        case .thisMonth: 1
        case .last3Months: 3
        case .last12Months: 12
        }
    }
}

/// A run of whole calendar months Spend is looked at over. Each transaction
/// counts in the month of its own date (not its Statement Month).
public struct SpendPeriod: Hashable, Sendable {
    public var first: StatementMonth
    public var last: StatementMonth

    /// `first` through `last`, both included.
    public init(from first: StatementMonth, through last: StatementMonth) {
        self.first = min(first, last)
        self.last = max(first, last)
    }

    /// The range's months, ending with `lastMonth` (usually the current month).
    public init(range: SpendRange, endingWith lastMonth: StatementMonth) {
        self.init(from: lastMonth.adding(months: 1 - range.monthCount), through: lastMonth)
    }

    /// One month on its own.
    public static func month(_ month: StatementMonth) -> SpendPeriod {
        SpendPeriod(from: month, through: month)
    }

    /// Oldest first.
    public var months: [StatementMonth] {
        var months: [StatementMonth] = []
        var month = first
        while month <= last {
            months.append(month)
            month = month.adding(months: 1)
        }
        return months
    }

    /// The period of the same length just before this one.
    public var previous: SpendPeriod {
        let count = months.count
        return SpendPeriod(from: first.adding(months: -count), through: first.adding(months: -1))
    }
}

/// Spend over a period, broken down by Category or by merchant, each
/// compared with the previous period.
public struct SpendBreakdown: Hashable, Sendable {
    public var period: SpendPeriod
    /// Spend in the period, CAD cents.
    public var totalCents: Int
    /// Spend in `period.previous`, CAD cents.
    public var previousTotalCents: Int
    /// Transactions counted in the period.
    public var transactionCount: Int
    /// Every Category (or merchant) with Spend transactions in the period,
    /// largest Spend first.
    public var items: [SpendItem]
}

/// One Category or merchant in a `SpendBreakdown`.
public struct SpendItem: Identifiable, Hashable, Sendable {
    /// The Category id, or the merchant name.
    public var id: String
    public var name: String
    /// `#RRGGBB`: the Category's colour (a merchant takes its Category's).
    public var colorHex: String
    /// An SF Symbol name: the Category's icon.
    public var iconName: String
    /// CAD cents. Can be negative when Refunds outweigh purchases.
    public var spendCents: Int
    public var transactionCount: Int
    /// Spend in the previous period, CAD cents.
    public var previousSpendCents: Int
    /// This item's part of the breakdown's total, 0…1 (0 when the total isn't positive).
    public var share: Double

    /// The change from the previous period as a fraction (0.25 is 25% more),
    /// or nil when there was no Spend before to compare with.
    public var changeFromPrevious: Double? {
        guard previousSpendCents > 0 else { return nil }
        return Double(spendCents) / Double(previousSpendCents) - 1
    }
}

/// Spend in one calendar month.
public struct MonthSpend: Hashable, Sendable {
    public var month: StatementMonth
    /// CAD cents.
    public var spendCents: Int
    public var transactionCount: Int
}

/// An Account with no Statement for a month, so Spend for that month is incomplete.
public struct MissingStatement: Hashable, Sendable {
    public var account: Account
    public var month: StatementMonth
}

extension LoonieTracker {
    /// Spend in `period` by Category, each compared with the previous period.
    public func spendByCategory(in period: SpendPeriod) throws -> SpendBreakdown {
        try database.read { db in
            let categories = Dictionary(
                try Row.fetchAll(db, sql: "SELECT * FROM categories").map { (($0["id"] as String), Category(row: $0)) },
                uniquingKeysWith: { first, _ in first }
            )
            return try Self.breakdown(in: period, groupedBy: Spend.categorySQL(), in: db) { id in
                let category = categories[id] ?? categories[Category.uncategorizedID]
                return (category?.name ?? id, category?.colorHex ?? "#5F6672", category?.iconName ?? "questionmark.circle")
            }
        }
    }

    /// Spend in `period` by merchant within one Category, each compared with
    /// the previous period. Merchants go by the name shown (after any rename).
    public func spendByMerchant(in period: SpendPeriod, categoryID: String) throws -> SpendBreakdown {
        try database.read { db in
            let category = try Row.fetchOne(db, sql: "SELECT * FROM categories WHERE id = ?", arguments: [categoryID])
                .map(Category.init(row:))
            return try Self.breakdown(
                in: period, groupedBy: "t.merchant_name",
                where: "\(Spend.categorySQL()) = ?", arguments: [categoryID], in: db
            ) { name in
                (name, category?.colorHex ?? "#5F6672", category?.iconName ?? "questionmark.circle")
            }
        }
    }

    /// Spend for each of the `count` months up to and including `lastMonth`,
    /// oldest first, months with no Spend included. Only one Category's
    /// Spend when `categoryID` is given.
    public func spendByMonth(months count: Int = 12, endingWith lastMonth: StatementMonth, categoryID: String? = nil) throws -> [MonthSpend] {
        let period = SpendPeriod(from: lastMonth.adding(months: 1 - count), through: lastMonth)
        return try database.read { db in
            var sql = """
                SELECT \(Spend.monthSQL()) AS month, SUM(t.amount_cents) AS spend, COUNT(*) AS n
                FROM transactions t
                WHERE \(Spend.countsSQL()) AND \(Spend.monthSQL()) BETWEEN ? AND ?
                """
            var arguments: StatementArguments = [period.first.iso, period.last.iso]
            if let categoryID {
                sql += " AND \(Spend.categorySQL()) = ?"
                arguments += [categoryID]
            }
            sql += " GROUP BY month"
            var byMonth: [String: (spend: Int, count: Int)] = [:]
            for row in try Row.fetchAll(db, sql: sql, arguments: arguments) {
                byMonth[row["month"]] = (row["spend"], row["n"])
            }
            return period.months.map { month in
                let found = byMonth[month.iso]
                return MonthSpend(month: month, spendCents: found?.spend ?? 0, transactionCount: found?.count ?? 0)
            }
        }
    }

    /// The transactions counted in a Category's Spend in `period` (only one
    /// merchant's when `merchant` is given), newest first. With
    /// `includingExcluded`, the Excluded ones that would otherwise count are
    /// listed too, so they can be shown crossed out and put back.
    public func spendTransactions(in period: SpendPeriod, categoryID: String, merchant: String? = nil,
                                  includingExcluded: Bool = false) throws -> [TransactionListItem] {
        let ids = try database.read { db in
            let counts = includingExcluded ? "(\(Spend.countsSQL()) OR \(Spend.excludedSQL()))" : Spend.countsSQL()
            var sql = """
                SELECT t.id FROM transactions t
                WHERE \(counts) AND \(Spend.monthSQL()) BETWEEN ? AND ? AND \(Spend.categorySQL()) = ?
                """
            var arguments: StatementArguments = [period.first.iso, period.last.iso, categoryID]
            if let merchant {
                sql += " AND t.merchant_name = ?"
                arguments += [merchant]
            }
            return Set(try String.fetchAll(db, sql: sql, arguments: arguments))
        }
        return try transactions().filter { ids.contains($0.id) }
    }

    /// Each Account and month in `period` with no Statement, by Account then
    /// month (see `statementCoverage`).
    public func missingStatements(in period: SpendPeriod) throws -> [MissingStatement] {
        try statementCoverage(months: period.months.count, endingWith: period.last).accounts.flatMap { row in
            row.cells.filter(\.isMissing).map { MissingStatement(account: row.account, month: $0.month) }
        }
    }

    // MARK: - Internal

    private static func breakdown(
        in period: SpendPeriod,
        groupedBy key: String,
        where condition: String = "1",
        arguments: StatementArguments = [],
        in db: Database,
        describe: (String) -> (name: String, colorHex: String, iconName: String)
    ) throws -> SpendBreakdown {
        func totals(_ period: SpendPeriod) throws -> [String: (spend: Int, count: Int)] {
            var totals: [String: (spend: Int, count: Int)] = [:]
            for row in try Row.fetchAll(db, sql: """
                SELECT \(key) AS key, SUM(t.amount_cents) AS spend, COUNT(*) AS n
                FROM transactions t
                WHERE \(Spend.countsSQL()) AND \(Spend.monthSQL()) BETWEEN ? AND ? AND \(condition)
                GROUP BY key
                """, arguments: [period.first.iso, period.last.iso] + arguments
            ) {
                totals[row["key"]] = (row["spend"], row["n"])
            }
            return totals
        }

        let current = try totals(period)
        let previous = try totals(period.previous)
        let total = current.values.reduce(0) { $0 + $1.spend }
        let items = current.map { id, value in
            let description = describe(id)
            return SpendItem(
                id: id,
                name: description.name,
                colorHex: description.colorHex,
                iconName: description.iconName,
                spendCents: value.spend,
                transactionCount: value.count,
                previousSpendCents: previous[id]?.spend ?? 0,
                share: total > 0 ? Double(value.spend) / Double(total) : 0
            )
        }
        .sorted { ($0.spendCents, $1.name) > ($1.spendCents, $0.name) }

        return SpendBreakdown(
            period: period,
            totalCents: total,
            previousTotalCents: previous.values.reduce(0) { $0 + $1.spend },
            transactionCount: current.values.reduce(0) { $0 + $1.count },
            items: items
        )
    }
}
