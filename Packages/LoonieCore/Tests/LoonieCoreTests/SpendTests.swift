import Testing
import LoonieCore
import StatementReader

@Suite("Spend: by Category, merchant and month, with the period before")
struct SpendTests {
    static func month(_ iso: String) -> StatementMonth { StatementMonth(iso: iso)! }

    /// February 2026 on its own.
    static let february = SpendPeriod.month(month("2026-02"))

    // MARK: - Periods

    @Test func dateRangesEndWithTheGivenMonth() {
        let december = Self.month("2026-12")

        #expect(SpendPeriod(range: .thisMonth, endingWith: december).months == [december])
        #expect(SpendPeriod(range: .last3Months, endingWith: december).months
                == ["2026-10", "2026-11", "2026-12"].map(Self.month))
        #expect(SpendPeriod(range: .last12Months, endingWith: december).months.first == Self.month("2026-01"))
        #expect(SpendPeriod(range: .last12Months, endingWith: december).months.count == 12)
    }

    @Test func thePreviousPeriodIsTheSameLengthJustBefore() {
        let period = SpendPeriod(range: .last3Months, endingWith: Self.month("2026-02"))

        #expect(period.previous.months == ["2025-09", "2025-10", "2025-11"].map(Self.month))
        #expect(SpendPeriod.month(Self.month("2026-01")).previous.months == [Self.month("2025-12")])
    }

    // MARK: - By Category

    @Test func spendByCategoryRanksCategoriesWithShareAndCount() throws {
        let tracker = try LoonieTracker.inMemory()
        try tracker.importStatement(Build.statement([
            Build.purchase("2026-02-03", "POS Purchase LOBLAWS #1032", 6000),
            Build.purchase("2026-02-10", "POS Purchase FARM BOY #27", 4000),
            Build.purchase("2026-02-11", "TIM HORTONS #2214", 500),
            Build.purchase("2026-02-12", "Bill Payment ROGERS", 9500),
        ]), from: Build.file())

        let spend = try tracker.spendByCategory(in: Self.february)

        #expect(spend.totalCents == 20000)
        #expect(spend.transactionCount == 4)
        #expect(spend.items.map(\.name) == ["Groceries", "Utilities", "Dining"])
        #expect(spend.items.map(\.spendCents) == [10000, 9500, 500])
        #expect(spend.items.map(\.transactionCount) == [2, 1, 1])
        #expect(spend.items.map(\.share) == [0.5, 0.475, 0.025])
        #expect(spend.items.first?.id == "groceries")
    }

    @Test func spendCountsOnlyTransactionsDatedInThePeriod() throws {
        let tracker = try LoonieTracker.inMemory()
        try tracker.importStatement(Build.statement(for: Build.visa, from: "2026-01-15", to: "2026-02-14", [
            Build.purchase("2026-01-20", "POS Purchase LOBLAWS #1032", 3000),
            Build.purchase("2026-02-03", "POS Purchase LOBLAWS #1032", 6000),
        ]), from: Build.file())

        #expect(try tracker.spendByCategory(in: Self.february).totalCents == 6000)
        #expect(try tracker.spendByCategory(in: .month(Self.month("2026-01"))).totalCents == 3000)
    }

    @Test func eachCategoryIsComparedWithThePreviousPeriod() throws {
        let tracker = try LoonieTracker.inMemory()
        try tracker.importStatement(Build.statement(from: "2026-01-01", to: "2026-01-31", [
            Build.purchase("2026-01-05", "POS Purchase LOBLAWS #1032", 8000),
            Build.purchase("2026-01-09", "Bill Payment ROGERS", 9500),
        ]), from: Build.file("jan.pdf"))
        try tracker.importStatement(Build.statement([
            Build.purchase("2026-02-03", "POS Purchase LOBLAWS #1032", 10000),
            Build.purchase("2026-02-11", "TIM HORTONS #2214", 500),
        ]), from: Build.file("feb.pdf"))

        let spend = try tracker.spendByCategory(in: Self.february)

        #expect(spend.previousTotalCents == 17500)
        let groceries = try #require(spend.items.first { $0.id == "groceries" })
        #expect(groceries.previousSpendCents == 8000)
        #expect(groceries.changeFromPrevious == 0.25)
        let dining = try #require(spend.items.first { $0.id == "dining" })
        #expect(dining.previousSpendCents == 0)
        #expect(dining.changeFromPrevious == nil)
        #expect(!spend.items.contains { $0.id == "utilities" }, "Only Categories with Spend in the period are listed")
    }

    // MARK: - What never counts

    @Test func transfersAreNeverCounted() throws {
        let tracker = try LoonieTracker.inMemory()
        try tracker.addRule(.description(contains: "TO SAVINGS", RuleActions(categoryID: Category.transferID)))
        try tracker.importStatement(Build.statement([
            Build.purchase("2026-02-03", "POS Purchase LOBLAWS #1032", 6000),
            Build.purchase("2026-02-04", "CREDIT CARD/LOC PAY. SCOTIA VISA", 50000),
            Build.purchase("2026-02-05", "Transfer TO SAVINGS 9876", 20000),
        ]), from: Build.file("chequing.pdf"))
        try tracker.importStatement(Build.statement(for: Build.visa, [
            Build.cardPayment("2026-02-06", "PAYMENT FROM - *****23*2345", 50000),
        ]), from: Build.file("visa.pdf"))

        let spend = try tracker.spendByCategory(in: Self.february)

        #expect(spend.totalCents == 6000)
        #expect(spend.items.map(\.id) == ["groceries"])
        #expect(try tracker.spendByMonth(months: 1, endingWith: Self.month("2026-02")).map(\.spendCents) == [6000])
    }

    @Test func cashBackNeverLowersSpend() throws {
        let tracker = try LoonieTracker.inMemory()
        // Even put in a Category that counts, Cash Back is not a Refund.
        try tracker.addRule(.description(contains: "CASH BACK", RuleActions(categoryID: "groceries"), stop: true))
        try tracker.importStatement(Build.statement(for: Build.visa, [
            Build.purchase("2026-02-03", "LOBLAWS #1032 TORONTO ON", 6000),
            Build.cashBack("2026-02-14", "CASH BACK REWARD", 1500),
        ]), from: Build.file())

        let spend = try tracker.spendByCategory(in: Self.february)

        #expect(spend.totalCents == 6000)
        #expect(spend.transactionCount == 1)
    }

    @Test func excludedTransactionsAreNeverCounted() throws {
        let tracker = try LoonieTracker.inMemory()
        try tracker.addRule(.description(contains: "LINKEDIN", RuleActions(categoryID: "subscriptions", exclude: .workExpense)))
        try tracker.importStatement(Build.statement(for: Build.visa, [
            Build.purchase("2026-02-03", "LOBLAWS #1032 TORONTO ON", 6000),
            Build.purchase("2026-02-04", "LINKEDIN PREMIUM", 3999),
        ]), from: Build.file())

        let spend = try tracker.spendByCategory(in: Self.february)

        #expect(spend.totalCents == 6000)
        #expect(!spend.items.contains { $0.id == "subscriptions" })
        #expect(try tracker.spendByMerchant(in: Self.february, categoryID: "subscriptions").items.isEmpty)
    }

    @Test func aRefundLowersSpendInItsCategory() throws {
        let tracker = try LoonieTracker.inMemory()
        try tracker.importStatement(Build.statement(for: Build.visa, [
            Build.purchase("2026-02-03", "AMZN MKTP CA*2K4L19", 20000),
            Build.purchase("2026-02-05", "LOBLAWS #1032 TORONTO ON", 6000),
            Build.refund("2026-02-20", "AMZN MKTP CA*9X8Y7Z", 5000),
        ]), from: Build.file())

        let spend = try tracker.spendByCategory(in: Self.february)

        #expect(spend.totalCents == 21000)
        let shopping = try #require(spend.items.first { $0.id == "shopping" })
        #expect(shopping.spendCents == 15000)
        #expect(shopping.transactionCount == 2)
    }

    @Test func importResultsAndTheStatementsListUseTheSameSpend() throws {
        let tracker = try LoonieTracker.inMemory()
        try tracker.addRule(.description(contains: "LINKEDIN", RuleActions(exclude: .workExpense)))

        let added = try #require(try tracker.importStatement(Build.statement(for: Build.visa, [
            Build.purchase("2026-02-03", "AMZN MKTP CA*2K4L19", 20000),
            Build.purchase("2026-02-04", "LINKEDIN PREMIUM", 3999),
            Build.refund("2026-02-20", "AMZN MKTP CA*9X8Y7Z", 5000),
            Build.cashBack("2026-02-14", "CASH BACK REWARD", 1500),
            Build.cardPayment("2026-02-06", "PAYMENT FROM - *****23*2345", 50000),
        ]), from: Build.file()).added)

        #expect(added.spendCents == 15000)
        #expect(try tracker.statements().map(\.spendCents) == [15000])
    }

    // MARK: - By merchant

    @Test func spendByMerchantRanksTheMerchantsOfOneCategory() throws {
        let tracker = try LoonieTracker.inMemory()
        try tracker.importStatement(Build.statement(from: "2026-01-01", to: "2026-01-31", [
            Build.purchase("2026-01-05", "POS Purchase LOBLAWS #1032", 4000),
        ]), from: Build.file("jan.pdf"))
        try tracker.importStatement(Build.statement([
            Build.purchase("2026-02-03", "POS Purchase LOBLAWS #1032", 3000),
            Build.purchase("2026-02-10", "POS Purchase LOBLAWS #2210", 2000),
            Build.purchase("2026-02-12", "POS Purchase FARM BOY #27", 7000),
            Build.purchase("2026-02-13", "TIM HORTONS #2214", 500),
        ]), from: Build.file("feb.pdf"))

        let spend = try tracker.spendByMerchant(in: Self.february, categoryID: "groceries")

        #expect(spend.totalCents == 12000)
        #expect(spend.items.map(\.name) == ["Farm Boy", "Loblaws"])
        #expect(spend.items.map(\.spendCents) == [7000, 5000])
        #expect(spend.items.map(\.transactionCount) == [1, 2])
        #expect(spend.items.map(\.previousSpendCents) == [0, 4000])
        #expect(spend.previousTotalCents == 4000)
    }

    @Test func theTransactionsOfAMerchantAreListedNewestFirst() throws {
        let tracker = try LoonieTracker.inMemory()
        try tracker.addRule(.description(contains: "#9999", RuleActions(exclude: .notMine)))
        try tracker.importStatement(Build.statement(from: "2026-01-01", to: "2026-02-28", [
            Build.purchase("2026-01-30", "POS Purchase LOBLAWS #1032", 4000),
            Build.purchase("2026-02-03", "POS Purchase LOBLAWS #1032", 3000),
            Build.purchase("2026-02-10", "POS Purchase LOBLAWS #2210", 2000),
            Build.purchase("2026-02-11", "POS Purchase LOBLAWS #9999", 2500),
            Build.purchase("2026-02-12", "POS Purchase FARM BOY #27", 7000),
        ]), from: Build.file())

        let listed = try tracker.spendTransactions(in: Self.february, categoryID: "groceries", merchant: "Loblaws")

        #expect(listed.map(\.amountCents) == [2000, 3000])
    }

    // MARK: - By month

    @Test func spendByMonthGivesEveryMonthEvenEmptyOnes() throws {
        let tracker = try LoonieTracker.inMemory()
        try tracker.importStatement(Build.statement(from: "2026-01-01", to: "2026-03-31", [
            Build.purchase("2026-01-05", "POS Purchase LOBLAWS #1032", 4000),
            Build.purchase("2026-01-09", "TIM HORTONS #2214", 500),
            Build.purchase("2026-03-03", "POS Purchase LOBLAWS #1032", 3000),
        ]), from: Build.file())

        let months = try tracker.spendByMonth(months: 4, endingWith: Self.month("2026-03"))

        #expect(months.map(\.month) == ["2025-12", "2026-01", "2026-02", "2026-03"].map(Self.month))
        #expect(months.map(\.spendCents) == [0, 4500, 0, 3000])
        #expect(months.map(\.transactionCount) == [0, 2, 0, 1])
    }

    @Test func spendByMonthCanBeForOneCategory() throws {
        let tracker = try LoonieTracker.inMemory()
        try tracker.importStatement(Build.statement(from: "2026-01-01", to: "2026-02-28", [
            Build.purchase("2026-01-05", "POS Purchase LOBLAWS #1032", 4000),
            Build.purchase("2026-01-09", "TIM HORTONS #2214", 500),
            Build.purchase("2026-02-09", "TIM HORTONS #2214", 700),
        ]), from: Build.file())

        let dining = try tracker.spendByMonth(months: 2, endingWith: Self.month("2026-02"), categoryID: "dining")

        #expect(dining.map(\.spendCents) == [500, 700])
    }

    // MARK: - Missing Statements

    @Test func monthsInThePeriodWithNoStatementForAnAccountAreMissing() throws {
        let tracker = try LoonieTracker.inMemory()
        try tracker.importStatement(Build.statement(from: "2026-01-01", to: "2026-01-31", [
            Build.purchase("2026-01-05", "POS Purchase LOBLAWS #1032", 4000),
        ]), from: Build.file("jan.pdf"))
        try tracker.importStatement(Build.statement(from: "2026-03-01", to: "2026-03-31", [
            Build.purchase("2026-03-05", "POS Purchase LOBLAWS #1032", 4000),
        ]), from: Build.file("mar.pdf"))
        try tracker.importStatement(Build.statement(for: Build.visa, from: "2026-02-15", to: "2026-03-14", [
            Build.purchase("2026-03-01", "TIM HORTONS #2214", 500),
        ]), from: Build.file("visa-mar.pdf"))

        let missing = try tracker.missingStatements(in: SpendPeriod(range: .last3Months, endingWith: Self.month("2026-03")))

        #expect(missing.map(\.account.name) == ["Basic Bank Account", "Scotia Momentum Visa", "Scotia Momentum Visa"])
        #expect(missing.map(\.month) == ["2026-02", "2026-01", "2026-02"].map(Self.month))
        #expect(try tracker.missingStatements(in: .month(Self.month("2026-03"))).isEmpty)
    }
}
