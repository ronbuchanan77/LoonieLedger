import Foundation
import Testing
import LoonieCore
import StatementReader

@Suite("Importing a read Statement")
struct ImportStatementTests {
    @Test func aNewTrackerHasNoTransactions() throws {
        let tracker = try LoonieTracker.inMemory()

        #expect(try tracker.transactions().isEmpty)
    }

    @Test func theResultNamesTheAccountPeriodAndCount() throws {
        let tracker = try LoonieTracker.inMemory()

        let result = try #require(try tracker.importStatement(
            Build.statement(from: "2026-01-15", to: "2026-02-14", [
                Build.purchase("2026-01-20", "POS Purchase LOBLAWS #1032", 4567),
                Build.purchase("2026-02-03", "Bill Payment ROGERS", 12005),
            ]),
            from: Build.file("feb.pdf")
        ).added)

        #expect(result.account.name == "Basic Bank Account")
        #expect(result.account.kind == .bank)
        #expect(result.account.lastFour == "2345")
        #expect(result.periodStart == Build.date("2026-01-15"))
        #expect(result.periodEnd == Build.date("2026-02-14"))
        #expect(result.statementMonth == StatementMonth(year: 2026, month: 2))
        #expect(result.transactionsAdded == 2)
        #expect(result.spendCents == 16572)
    }

    @Test func importedTransactionsAreListedNewestFirst() throws {
        let tracker = try LoonieTracker.inMemory()

        try tracker.importStatement(Build.statement([
            Build.purchase("2026-02-03", "POS Purchase LOBLAWS #1032", 4567),
            Build.purchase("2026-02-09", "Bill Payment ROGERS", 12005),
            Build.purchase("2026-02-09", "POS Purchase TIM HORTONS #22", 350),
        ]), from: Build.file())

        let listed = try tracker.transactions()
        #expect(listed.map(\.rawDescription) == [
            "POS Purchase TIM HORTONS #22",
            "Bill Payment ROGERS",
            "POS Purchase LOBLAWS #1032",
        ])
        #expect(listed.map(\.amountCents) == [350, 12005, 4567])
        #expect(listed.map(\.date) == [Build.date("2026-02-09"), Build.date("2026-02-09"), Build.date("2026-02-03")])
        #expect(listed.allSatisfy { $0.kind == .purchase && $0.accountName == "Basic Bank Account" })
    }

    @Test func statementsForTheSameAccountShareOneAccount() throws {
        let tracker = try LoonieTracker.inMemory()

        let february = try tracker.importStatement(Build.statement([
            Build.purchase("2026-02-03", "POS Purchase LOBLAWS #1032", 4567),
        ]), from: Build.file("feb.pdf"))
        let march = try tracker.importStatement(Build.statement(from: "2026-03-01", to: "2026-03-31", [
            Build.purchase("2026-03-04", "POS Purchase LOBLAWS #1032", 6120),
        ]), from: Build.file("mar.pdf"))

        #expect(february.added?.account == march.added?.account)
        #expect(try tracker.transactions().map(\.amountCents) == [6120, 4567])
    }

    @Test func transactionsFromSeveralAccountsAreListedTogether() throws {
        let tracker = try LoonieTracker.inMemory()

        try tracker.importStatement(Build.statement(for: Build.chequing, [
            Build.purchase("2026-02-03", "POS Purchase LOBLAWS #1032", 4567),
        ]), from: Build.file("chequing.pdf"))
        try tracker.importStatement(Build.statement(for: Build.savings, [
            Build.purchase("2026-02-05", "POS Purchase IKEA", 19999),
        ]), from: Build.file("savings.pdf"))

        #expect(try tracker.transactions().map(\.accountName) == ["Momentum Savings", "Basic Bank Account"])
    }

    @Test func transactionsAreKeptInTheDatabaseFile() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("LoonieTracker.sqlite")

        try LoonieTracker(databaseAt: url).importStatement(Build.statement([
            Build.purchase("2026-02-03", "POS Purchase LOBLAWS #1032", 4567),
        ]), from: Build.file())

        let reopened = try LoonieTracker(databaseAt: url)
        #expect(try reopened.transactions().map(\.rawDescription) == ["POS Purchase LOBLAWS #1032"])
    }
}
