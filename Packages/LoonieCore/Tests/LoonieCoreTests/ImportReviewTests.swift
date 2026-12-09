import Testing
import LoonieCore
import StatementReader

/// Reviewing an import: the transactions it added, how many are
/// Uncategorized, and Excluding some of them in one step. The test merchants
/// are made up so no Starter Rule matches them, except Loblaws (Groceries).
@Suite("Review after import")
struct ImportReviewTests {
    let tracker: LoonieTracker

    static let february = SpendPeriod.month(StatementMonth(iso: "2026-02")!)

    init() throws {
        tracker = try LoonieTracker.inMemory()
    }

    @Test func theReviewListsTheTransactionsTheImportAdded() throws {
        let imported = try tracker.importPurchases(["ZORBA TAVERNA", "PLAKA CAFE"])

        let review = try tracker.importReview(forStatement: imported.statementID)

        #expect(review.transactions.map(\.rawDescription) == ["PLAKA CAFE", "ZORBA TAVERNA"])
    }

    @Test func theReviewLeavesOutOverlappingTransactionsAnEarlierStatementAdded() throws {
        try tracker.importStatement(Build.statement(from: "2026-01-15", to: "2026-02-14", [
            Build.purchase("2026-02-03", "ZORBA TAVERNA", 4567),
        ]), from: Build.file("jan-feb.pdf"))

        let overlap = try #require(try tracker.importStatement(Build.statement(from: "2026-02-01", to: "2026-02-28", [
            Build.purchase("2026-02-03", "ZORBA TAVERNA", 4567),
            Build.purchase("2026-02-20", "PLAKA CAFE", 1999),
        ]), from: Build.file("feb.pdf")).added)

        #expect(try tracker.importReview(forStatement: overlap.statementID).transactions.map(\.rawDescription)
                == ["PLAKA CAFE"])
    }

    @Test func theReviewOfAnUnknownStatementIsEmpty() throws {
        try tracker.importPurchases(["ZORBA TAVERNA"])

        let review = try tracker.importReview(forStatement: "nope")

        #expect(review.transactions.isEmpty)
        #expect(review.uncategorizedCount == 0)
    }

    @Test func aRulesExclusionShowsInTheReviewWithTheRuleNamed() throws {
        let rule = try tracker.addRule(.description(contains: "ZORBA", name: "Zorba is work", RuleActions(exclude: .workExpense)))
        let imported = try tracker.importPurchases(["ZORBA TAVERNA", "PLAKA CAFE"])

        let review = try tracker.importReview(forStatement: imported.statementID)

        #expect(review.transactions.map(\.exclusion) == [
            nil,
            Exclusion(reason: .workExpense, note: nil, by: .rule(RuleReference(id: rule.id, name: "Zorba is work"))),
        ])
    }

    @Test func theReviewCountsTheImportsUncategorizedTransactions() throws {
        try tracker.importPurchases(["PLAKA CAFE"], file: "earlier.pdf")
        let imported = try tracker.importStatement(Build.statement(from: "2026-03-01", to: "2026-03-31", [
            Build.purchase("2026-03-02", "ZORBA TAVERNA", 1000),
            Build.purchase("2026-03-03", "POS Purchase LOBLAWS #1032", 4567),
            Build.purchase("2026-03-04", "MYSTERY SHOP", 500),
        ]), from: Build.file("mar.pdf")).added

        let review = try tracker.importReview(forStatement: try #require(imported).statementID)

        #expect(review.uncategorizedCount == 2)
    }

    @Test func theUncategorizedLinkListsOnlyThatStatementsUncategorizedTransactions() throws {
        try tracker.importPurchases(["PLAKA CAFE"], file: "earlier.pdf")
        let imported = try #require(try tracker.importStatement(Build.statement(from: "2026-03-01", to: "2026-03-31", [
            Build.purchase("2026-03-02", "ZORBA TAVERNA", 1000),
            Build.purchase("2026-03-03", "POS Purchase LOBLAWS #1032", 4567),
        ]), from: Build.file("mar.pdf")).added)

        let listed = try tracker.transactions(matching: TransactionFilter(show: .uncategorized, statementID: imported.statementID))

        #expect(listed.map(\.rawDescription) == ["ZORBA TAVERNA"])
    }

    @Test func tickedTransactionsAreExcludedTogetherWithOneReasonAndNote() throws {
        let imported = try tracker.importPurchases(["ZORBA TAVERNA", "PLAKA CAFE", "MYSTERY SHOP"])
        let review = try tracker.importReview(forStatement: imported.statementID)
        let ticked = review.transactions.filter { $0.rawDescription != "MYSTERY SHOP" }.map(\.id)

        try tracker.exclude(transactions: ticked, reason: .workExpense, note: "Calgary trip")

        let after = try tracker.importReview(forStatement: imported.statementID).transactions
        #expect(after.map(\.exclusion) == [
            nil,
            Exclusion(reason: .workExpense, note: "Calgary trip", by: .hand),
            Exclusion(reason: .workExpense, note: "Calgary trip", by: .hand),
        ])
        #expect(try tracker.spendByCategory(in: Self.february).totalCents == 1002)
    }

    // MARK: Reviewing a whole batch of imports

    @Test func aBatchReviewGroupsTheAddedTransactionsByStatementInImportOrder() throws {
        let march = try #require(try tracker.importStatement(Build.statement(from: "2026-03-01", to: "2026-03-31", [
            Build.purchase("2026-03-02", "ZORBA TAVERNA", 1000),
        ]), from: Build.file("mar.pdf")).added)
        let february = try #require(try tracker.importStatement(Build.statement(from: "2026-02-01", to: "2026-02-28", [
            Build.purchase("2026-02-03", "PLAKA CAFE", 1999),
            Build.purchase("2026-02-20", "MYSTERY SHOP", 500),
        ]), from: Build.file("feb.pdf")).added)

        let reviews = try tracker.importReview(forStatements: [march.statementID, february.statementID])

        #expect(reviews.map(\.statementID) == [march.statementID, february.statementID])
        #expect(reviews.map { $0.transactions.map(\.rawDescription) } == [["ZORBA TAVERNA"], ["MYSTERY SHOP", "PLAKA CAFE"]])
        #expect(reviews.map(\.uncategorizedCount) == [1, 2])
    }

    @Test func aBatchReviewLeavesOutStatementsThatAddedNothingNew() throws {
        let first = try #require(try tracker.importStatement(Build.statement(from: "2026-02-01", to: "2026-02-28", [
            Build.purchase("2026-02-03", "ZORBA TAVERNA", 4567),
        ]), from: Build.file("feb.pdf")).added)
        let allOverlap = try #require(try tracker.importStatement(Build.statement(from: "2026-02-01", to: "2026-02-14", [
            Build.purchase("2026-02-03", "ZORBA TAVERNA", 4567),
        ]), from: Build.file("feb-first-half.pdf")).added)

        let reviews = try tracker.importReview(forStatements: [first.statementID, allOverlap.statementID, "nope"])

        #expect(reviews.map(\.statementID) == [first.statementID])
    }

    @Test func aBatchThatAddedNothingHasNothingToReview() throws {
        #expect(try tracker.importReview(forStatements: []).isEmpty)
        #expect(try tracker.importReview(forStatements: ["nope"]).isEmpty)
    }
}
