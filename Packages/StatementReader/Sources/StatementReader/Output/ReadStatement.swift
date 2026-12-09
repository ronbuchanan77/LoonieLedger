/// What the Statement Reader found in one Scotiabank PDF: one Account over one
/// statement period, and its transactions.
public struct ReadStatement: Hashable, Sendable {
    public var account: ReadAccount
    public var periodStart: CalendarDate
    public var periodEnd: CalendarDate
    /// In the order they appear on the Statement.
    public var transactions: [ReadTransaction]

    public init(account: ReadAccount, periodStart: CalendarDate, periodEnd: CalendarDate, transactions: [ReadTransaction]) {
        self.account = account
        self.periodStart = periodStart
        self.periodEnd = periodEnd
        self.transactions = transactions
    }

    /// The calendar month the period ends in.
    public var statementMonth: StatementMonth {
        StatementMonth(year: periodEnd.year, month: periodEnd.month)
    }
}

public enum AccountKind: String, Hashable, Sendable, Codable {
    /// A chequing or savings Account.
    case bank
    case creditCard = "credit_card"
}

public struct ReadAccount: Hashable, Sendable {
    public var kind: AccountKind
    /// The product name printed on the Statement, e.g. "Basic Bank Account".
    public var name: String
    /// The last four digits of the account number; the rest is never kept.
    public var lastFour: String

    public init(kind: AccountKind, name: String, lastFour: String) {
        self.kind = kind
        self.name = name
        self.lastFour = lastFour
    }
}

public enum TransactionKind: String, Hashable, Sendable, Codable {
    case purchase
    case refund
    case cardPayment = "card_payment"
    case cashBack = "cash_back"
}

/// An amount in another currency, as printed on the Statement.
public struct OriginalAmount: Hashable, Sendable {
    public var cents: Int
    /// ISO currency code, e.g. "USD".
    public var currency: String

    public init(cents: Int, currency: String) {
        self.cents = cents
        self.currency = currency
    }
}

public struct ReadTransaction: Hashable, Sendable {
    public var date: CalendarDate
    /// The description exactly as the bank printed it.
    public var rawDescription: String
    /// Signed CAD cents: positive is money going out (Spend), negative is money
    /// coming back (a Refund or Cash Back on a Credit Card).
    public var amountCents: Int
    /// Set when the transaction was in a foreign-currency section.
    public var originalAmount: OriginalAmount?
    public var kind: TransactionKind

    public init(date: CalendarDate, rawDescription: String, amountCents: Int, originalAmount: OriginalAmount? = nil, kind: TransactionKind) {
        self.date = date
        self.rawDescription = rawDescription
        self.amountCents = amountCents
        self.originalAmount = originalAmount
        self.kind = kind
    }
}
