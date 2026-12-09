import Testing
import LoonieCore
import StatementReader

@Suite("Duplicate and overlapping Statements")
struct DeduplicationTests {
    @Test func theSameFileTwiceIsSkippedAsADuplicate() throws {
        let tracker = try LoonieTracker.inMemory()
        let february = Build.statement([
            Build.purchase("2026-02-03", "POS Purchase LOBLAWS #1032", 4567),
        ])

        let first = try tracker.importStatement(february, from: Build.file("feb.pdf"))
        let second = try tracker.importStatement(february, from: Build.file("feb.pdf"))

        #expect(first.added?.transactionsAdded == 1)
        #expect(second == .skippedAsDuplicate(fileName: "feb.pdf"))
        #expect(try tracker.transactions().count == 1)
        #expect(try tracker.statements().count == 1)
    }

    @Test func theSameFileUnderAnotherNameIsStillADuplicate() throws {
        let tracker = try LoonieTracker.inMemory()
        let february = Build.statement([Build.purchase("2026-02-03", "POS Purchase LOBLAWS #1032", 4567)])

        try tracker.importStatement(february, from: StatementFile(name: "feb.pdf", contentHash: "abc"))
        let again = try tracker.importStatement(february, from: StatementFile(name: "feb (1).pdf", contentHash: "abc"))

        #expect(again == .skippedAsDuplicate(fileName: "feb (1).pdf"))
    }

    @Test func anOverlappingStatementAddsOnlyUnseenTransactions() throws {
        let tracker = try LoonieTracker.inMemory()
        try tracker.importStatement(Build.statement(from: "2026-01-15", to: "2026-02-14", [
            Build.purchase("2026-02-03", "POS Purchase LOBLAWS #1032", 4567),
            Build.purchase("2026-02-10", "Bill Payment ROGERS", 12005),
        ]), from: Build.file("jan-feb.pdf"))

        let overlap = try tracker.importStatement(Build.statement(from: "2026-02-01", to: "2026-02-28", [
            Build.purchase("2026-02-03", "POS Purchase LOBLAWS #1032", 4567),
            Build.purchase("2026-02-10", "Bill Payment ROGERS", 12005),
            Build.purchase("2026-02-20", "POS Purchase IKEA", 19999),
        ]), from: Build.file("feb.pdf"))

        #expect(overlap.added?.transactionsAdded == 1)
        #expect(try tracker.transactions().map(\.rawDescription) == [
            "POS Purchase IKEA",
            "Bill Payment ROGERS",
            "POS Purchase LOBLAWS #1032",
        ])
    }

    @Test func descriptionsThatDifferOnlyInSpacingOrCaseAreTheSameTransaction() throws {
        let tracker = try LoonieTracker.inMemory()
        try tracker.importStatement(Build.statement([
            Build.purchase("2026-02-03", "POS Purchase LOBLAWS #1032", 4567),
        ]), from: Build.file("a.pdf"))

        let overlap = try tracker.importStatement(Build.statement([
            Build.purchase("2026-02-03", "POS purchase  Loblaws #1032 ", 4567),
        ]), from: Build.file("b.pdf"))

        #expect(overlap.added?.transactionsAdded == 0)
        #expect(try tracker.transactions().count == 1)
    }

    @Test func theSamePurchaseOnAnotherAccountIsNotADuplicate() throws {
        let tracker = try LoonieTracker.inMemory()
        try tracker.importStatement(Build.statement(for: Build.chequing, [
            Build.purchase("2026-02-03", "POS Purchase LOBLAWS #1032", 4567),
        ]), from: Build.file("chequing.pdf"))

        let savings = try tracker.importStatement(Build.statement(for: Build.savings, [
            Build.purchase("2026-02-03", "POS Purchase LOBLAWS #1032", 4567),
        ]), from: Build.file("savings.pdf"))

        #expect(savings.added?.transactionsAdded == 1)
    }

    @Test func twoIdenticalCoffeesOnTheSameDayAreBothKept() throws {
        let tracker = try LoonieTracker.inMemory()

        let result = try tracker.importStatement(Build.statement([
            Build.purchase("2026-02-09", "POS Purchase TIM HORTONS #22", 350),
            Build.purchase("2026-02-09", "POS Purchase TIM HORTONS #22", 350),
        ]), from: Build.file())

        #expect(result.added?.transactionsAdded == 2)
        #expect(try tracker.transactions().map(\.amountCents) == [350, 350])
    }

    @Test func twoCoffeesSurviveAnOverlappingStatementWithoutDoubling() throws {
        let tracker = try LoonieTracker.inMemory()
        let coffees = [
            Build.purchase("2026-02-09", "POS Purchase TIM HORTONS #22", 350),
            Build.purchase("2026-02-09", "POS Purchase TIM HORTONS #22", 350),
        ]
        try tracker.importStatement(Build.statement(from: "2026-01-10", to: "2026-02-09", coffees), from: Build.file("a.pdf"))

        let overlap = try tracker.importStatement(
            Build.statement(from: "2026-02-09", to: "2026-03-08", coffees + [
                Build.purchase("2026-02-09", "POS Purchase TIM HORTONS #22", 350),
            ]),
            from: Build.file("b.pdf")
        )

        #expect(overlap.added?.transactionsAdded == 1)
        #expect(try tracker.transactions().count == 3)
    }

    @Test func theResultReportsTheSpendOfWhatWasAdded() throws {
        let tracker = try LoonieTracker.inMemory()
        try tracker.importStatement(Build.statement([
            Build.purchase("2026-02-03", "POS Purchase LOBLAWS #1032", 4567),
        ]), from: Build.file("a.pdf"))

        let overlap = try tracker.importStatement(Build.statement([
            Build.purchase("2026-02-03", "POS Purchase LOBLAWS #1032", 4567),
            Build.purchase("2026-02-10", "Bill Payment ROGERS", 12005),
            Build.purchase("2026-02-11", "POS Purchase TIM HORTONS #22", 350),
        ]), from: Build.file("b.pdf"))

        #expect(overlap.added?.spendCents == 12355)
    }
}
