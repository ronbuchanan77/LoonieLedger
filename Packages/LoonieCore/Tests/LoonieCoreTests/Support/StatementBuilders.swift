import LoonieCore
import StatementReader

/// Read Statements built in the test, as the Statement Reader would return them.
enum Build {
    static let chequing = ReadAccount(kind: .bank, name: "Basic Bank Account", lastFour: "2345")
    static let savings = ReadAccount(kind: .bank, name: "Momentum Savings", lastFour: "9876")
    static let visa = ReadAccount(kind: .creditCard, name: "Scotia Momentum Visa Infinite card", lastFour: "1234")

    static func date(_ iso: String) -> CalendarDate { CalendarDate(iso: iso)! }

    static func purchase(_ iso: String, _ description: String, _ cents: Int) -> ReadTransaction {
        ReadTransaction(date: date(iso), rawDescription: description, amountCents: cents, kind: .purchase)
    }

    static func cardPayment(_ iso: String, _ description: String, _ cents: Int) -> ReadTransaction {
        ReadTransaction(date: date(iso), rawDescription: description, amountCents: -cents, kind: .cardPayment)
    }

    static func cashBack(_ iso: String, _ description: String, _ cents: Int) -> ReadTransaction {
        ReadTransaction(date: date(iso), rawDescription: description, amountCents: -cents, kind: .cashBack)
    }

    static func refund(_ iso: String, _ description: String, _ cents: Int) -> ReadTransaction {
        ReadTransaction(date: date(iso), rawDescription: description, amountCents: -cents, kind: .refund)
    }

    /// A card transaction of any kind, optionally converted from USD.
    static func card(
        _ iso: String, _ description: String, _ cents: Int, _ kind: TransactionKind,
        usd: Int? = nil
    ) -> ReadTransaction {
        ReadTransaction(
            date: date(iso), rawDescription: description, amountCents: cents,
            originalAmount: usd.map { OriginalAmount(cents: $0, currency: "USD") }, kind: kind
        )
    }

    static func statement(
        for account: ReadAccount = chequing,
        from start: String = "2026-02-01",
        to end: String = "2026-02-28",
        _ transactions: [ReadTransaction]
    ) -> ReadStatement {
        ReadStatement(account: account, periodStart: date(start), periodEnd: date(end), transactions: transactions)
    }

    static func file(_ name: String = "statement.pdf") -> StatementFile {
        StatementFile(name: name, contentHash: "hash-of-\(name)")
    }
}
