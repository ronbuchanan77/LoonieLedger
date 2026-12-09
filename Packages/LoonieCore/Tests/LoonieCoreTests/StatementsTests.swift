import Testing
import LoonieCore
import StatementReader

@Suite("The Statements screen: list, Remove and coverage")
struct StatementsTests {
    @Test func everyStatementIsListedWithItsAccountPeriodFileCountAndSpend() throws {
        let tracker = try LoonieTracker.inMemory()
        try tracker.importStatement(Build.statement(from: "2026-01-01", to: "2026-01-31", [
            Build.purchase("2026-01-05", "POS Purchase LOBLAWS #1032", 4567),
        ]), from: Build.file("jan.pdf"))
        try tracker.importStatement(Build.statement(from: "2026-02-01", to: "2026-02-28", [
            Build.purchase("2026-02-03", "POS Purchase LOBLAWS #1032", 6120),
            Build.purchase("2026-02-10", "Bill Payment ROGERS", 12005),
        ]), from: Build.file("feb.pdf"))

        let listed = try tracker.statements()

        #expect(listed.map(\.fileName) == ["feb.pdf", "jan.pdf"])
        #expect(listed.map(\.statementMonth) == [StatementMonth(year: 2026, month: 2), StatementMonth(year: 2026, month: 1)])
        #expect(listed.map(\.transactionCount) == [2, 1])
        #expect(listed.map(\.spendCents) == [18125, 4567])
        #expect(listed[0].account.name == "Basic Bank Account")
        #expect(listed[0].periodStart == Build.date("2026-02-01"))
        #expect(listed[0].periodEnd == Build.date("2026-02-28"))
    }

    @Test func anOverlappingStatementCountsOnlyTheTransactionsItAdded() throws {
        let tracker = try LoonieTracker.inMemory()
        try tracker.importStatement(Build.statement(from: "2026-01-15", to: "2026-02-14", [
            Build.purchase("2026-02-03", "POS Purchase LOBLAWS #1032", 4567),
        ]), from: Build.file("a.pdf"))
        try tracker.importStatement(Build.statement(from: "2026-02-01", to: "2026-02-28", [
            Build.purchase("2026-02-03", "POS Purchase LOBLAWS #1032", 4567),
            Build.purchase("2026-02-20", "POS Purchase IKEA", 19999),
        ]), from: Build.file("b.pdf"))

        let b = try #require(try tracker.statements().first { $0.fileName == "b.pdf" })
        #expect(b.transactionCount == 1)
        #expect(b.spendCents == 19999)
    }

    @Test func removingAStatementRemovesItsTransactions() throws {
        let tracker = try LoonieTracker.inMemory()
        try tracker.importStatement(Build.statement(from: "2026-01-01", to: "2026-01-31", [
            Build.purchase("2026-01-05", "POS Purchase LOBLAWS #1032", 4567),
        ]), from: Build.file("jan.pdf"))
        let february = try #require(try tracker.importStatement(Build.statement([
            Build.purchase("2026-02-03", "POS Purchase LOBLAWS #1032", 6120),
            Build.purchase("2026-02-10", "Bill Payment ROGERS", 12005),
        ]), from: Build.file("feb.pdf")).added)

        try tracker.removeStatement(id: february.statementID)

        #expect(try tracker.statements().map(\.fileName) == ["jan.pdf"])
        #expect(try tracker.transactions().map(\.amountCents) == [4567])
    }

    @Test func aRemovedStatementCanBeImportedAgain() throws {
        let tracker = try LoonieTracker.inMemory()
        let february = Build.statement([Build.purchase("2026-02-03", "POS Purchase LOBLAWS #1032", 6120)])
        let first = try #require(try tracker.importStatement(february, from: Build.file("feb.pdf")).added)

        try tracker.removeStatement(id: first.statementID)
        let again = try tracker.importStatement(february, from: Build.file("feb.pdf"))

        #expect(again.added?.transactionsAdded == 1)
    }

    @Test func coverageHasOneCellPerMonthEndingWithTheGivenMonth() throws {
        let tracker = try LoonieTracker.inMemory()
        try tracker.importStatement(Build.statement([
            Build.purchase("2026-02-03", "POS Purchase LOBLAWS #1032", 6120),
        ]), from: Build.file())

        let coverage = try tracker.statementCoverage(months: 12, endingWith: StatementMonth(year: 2026, month: 3))

        #expect(coverage.months.first == StatementMonth(year: 2025, month: 4))
        #expect(coverage.months.last == StatementMonth(year: 2026, month: 3))
        #expect(coverage.months.count == 12)
        #expect(coverage.accounts.count == 1)
        #expect(coverage.accounts[0].cells.map(\.month) == coverage.months)
    }

    @Test func coverageShowsTransactionCountsAndMarksMissingMonths() throws {
        let tracker = try LoonieTracker.inMemory()
        try tracker.importStatement(Build.statement(from: "2026-01-01", to: "2026-01-31", [
            Build.purchase("2026-01-05", "POS Purchase LOBLAWS #1032", 4567),
        ]), from: Build.file("chequing-jan.pdf"))
        try tracker.importStatement(Build.statement(from: "2026-03-01", to: "2026-03-31", [
            Build.purchase("2026-03-05", "POS Purchase LOBLAWS #1032", 4567),
            Build.purchase("2026-03-06", "Bill Payment ROGERS", 12005),
        ]), from: Build.file("chequing-mar.pdf"))
        try tracker.importStatement(Build.statement(for: Build.savings, from: "2026-02-01", to: "2026-02-28", [
            Build.purchase("2026-02-05", "POS Purchase IKEA", 19999),
        ]), from: Build.file("savings-feb.pdf"))

        let coverage = try tracker.statementCoverage(months: 3, endingWith: StatementMonth(year: 2026, month: 3))

        #expect(coverage.accounts.map(\.account.name) == ["Basic Bank Account", "Momentum Savings"])
        let chequing = coverage.accounts[0].cells
        #expect(chequing.map(\.isMissing) == [false, true, false])
        #expect(chequing.map(\.transactionCount) == [1, 0, 2])
        let savings = coverage.accounts[1].cells
        #expect(savings.map(\.isMissing) == [true, false, true])
        #expect(coverage.missingCount == 3)
    }

    @Test func aCardStatementCountsInTheMonthItsPeriodEnds() throws {
        let tracker = try LoonieTracker.inMemory()
        let visa = ReadAccount(kind: .creditCard, name: "Scene+ Visa", lastFour: "4321")
        try tracker.importStatement(Build.statement(for: visa, from: "2025-11-15", to: "2025-12-14", [
            Build.purchase("2025-11-20", "LOBLAWS #1032", 4567),
        ]), from: Build.file("visa.pdf"))

        let coverage = try tracker.statementCoverage(months: 2, endingWith: StatementMonth(year: 2025, month: 12))

        #expect(coverage.accounts[0].cells.map(\.isMissing) == [true, false])
    }

    @Test func aRemovedStatementLeavesItsMonthMissing() throws {
        let tracker = try LoonieTracker.inMemory()
        try tracker.importStatement(Build.statement(from: "2026-01-01", to: "2026-01-31", [
            Build.purchase("2026-01-05", "POS Purchase LOBLAWS #1032", 4567),
        ]), from: Build.file("jan.pdf"))
        let february = try #require(try tracker.importStatement(Build.statement([
            Build.purchase("2026-02-03", "POS Purchase LOBLAWS #1032", 6120),
        ]), from: Build.file("feb.pdf")).added)

        try tracker.removeStatement(id: february.statementID)
        let coverage = try tracker.statementCoverage(months: 2, endingWith: StatementMonth(year: 2026, month: 2))

        #expect(coverage.accounts[0].cells.map(\.isMissing) == [false, true])
    }

    @Test func coverageWorksAcrossTheYearEnd() throws {
        let tracker = try LoonieTracker.inMemory()

        let coverage = try tracker.statementCoverage(months: 3, endingWith: StatementMonth(year: 2026, month: 1))

        #expect(coverage.months == [
            StatementMonth(year: 2025, month: 11),
            StatementMonth(year: 2025, month: 12),
            StatementMonth(year: 2026, month: 1),
        ])
        #expect(coverage.accounts.isEmpty)
    }
}
