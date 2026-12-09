import Testing
import LoonieCore
import StatementReader

@Suite("Importing a Credit Card Statement")
struct CreditCardImportTests {
    @Test func cardTransactionsKeepTheirKind() throws {
        let tracker = try LoonieTracker.inMemory()

        try tracker.importStatement(Build.statement(for: Build.visa, from: "2026-11-15", to: "2026-12-14", [
            Build.card("2026-11-16", "TIM HORTONS #1234", 345, .purchase),
            Build.card("2026-11-17", "PAYMENT FROM - *****12*3456", -50000, .cardPayment),
            Build.card("2026-11-18", "CASH BACK REWARD", -2418, .cashBack),
            Build.card("2026-11-19", "SPORT CHEK #512", -7999, .refund),
        ]), from: Build.file("visa.pdf"))

        let listed = try tracker.transactions()
        #expect(listed.map(\.kind) == [.refund, .cashBack, .cardPayment, .purchase])
        #expect(listed.map(\.amountCents) == [-7999, -2418, -50000, 345])
        #expect(listed.allSatisfy { $0.accountName == "Scotia Momentum Visa Infinite card" && $0.accountLastFour == "1234" })
    }

    @Test func aCardStatementBelongsToTheMonthItsPeriodEnds() throws {
        let tracker = try LoonieTracker.inMemory()

        let result = try tracker.importStatement(Build.statement(for: Build.visa, from: "2026-11-15", to: "2026-12-14", [
            Build.card("2026-11-16", "TIM HORTONS #1234", 345, .purchase),
        ]), from: Build.file("visa.pdf"))

        #expect(result.added?.account.kind == .creditCard)
        #expect(result.added?.statementMonth == StatementMonth(year: 2026, month: 12))
    }

    @Test func theOriginalUSDAmountIsListedWithTheCADAmount() throws {
        let tracker = try LoonieTracker.inMemory()

        try tracker.importStatement(Build.statement(for: Build.visa, from: "2026-11-15", to: "2026-12-14", [
            Build.card("2026-11-16", "TIM HORTONS #1234", 345, .purchase),
            Build.card("2026-11-25", "AMAZON.COM SEATTLE WA", 6124, .purchase, usd: 4500),
        ]), from: Build.file("visa.pdf"))

        let listed = try tracker.transactions()
        #expect(listed.map(\.amountCents) == [6124, 345])
        #expect(listed.map(\.originalAmount) == [OriginalAmount(cents: 4500, currency: "USD"), nil])
    }
}
