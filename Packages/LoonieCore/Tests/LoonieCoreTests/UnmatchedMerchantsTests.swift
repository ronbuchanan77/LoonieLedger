import Testing
import LoonieCore

/// The merchants no Rule matches yet: the user's to-do list for new Rules.
@Suite("Unmatched merchants")
struct UnmatchedMerchantsTests {
    let tracker: LoonieTracker

    init() throws {
        tracker = try LoonieTracker.inMemory()
    }

    @Test func listsMerchantsNoRuleMatchesWithCountAndSpend() throws {
        try tracker.importStatement(Build.statement(for: Build.visa, [
            Build.purchase("2026-02-02", "ZORBA TAVERNA #12", 4500),
            Build.purchase("2026-02-09", "ZORBA TAVERNA #12", 3000),
            Build.refund("2026-02-10", "ZORBA TAVERNA #12", 1000),
            Build.purchase("2026-02-03", "MEZES", 8000),
            Build.purchase("2026-02-04", "THE WREN", 2000),
            Build.purchase("2026-02-05", "TIM HORTONS #2214", 300),             // a Starter Rule matches
            Build.cardPayment("2026-02-12", "PAYMENT FROM - *****21*2345", 50000), // so does this
        ]), from: Build.file())

        let merchants = try tracker.unmatchedMerchants()

        #expect(merchants.map(\.merchantName) == ["Zorba Taverna", "Mezes", "The Wren"])
        #expect(merchants.map(\.transactionCount) == [3, 1, 1])
        #expect(merchants.map(\.spendCents) == [6500, 8000, 2000])
        let zorba = try #require(merchants.first)
        #expect(try tracker.transactions().first { $0.id == zorba.exampleTransactionID }?.merchantName == "Zorba Taverna")
    }

    @Test func aMerchantLeavesTheListOnceARuleMatchesIt() throws {
        try tracker.importPurchases(["ZORBA TAVERNA", "MEZES"])

        try tracker.addRule(RuleDraft(name: "Zorba", conditions: [.merchantName(.isAnyOf(["Zorba Taverna"]))],
                                      actions: RuleActions(addTags: ["greek"])))

        #expect(try tracker.unmatchedMerchants().map(\.merchantName) == ["Mezes"])
    }

    @Test func excludedTransactionsCountButAddNoSpend() throws {
        try tracker.importPurchases(["MEZES"])
        try tracker.exclude(transaction: try tracker.transaction("MEZES").id, reason: .workExpense)

        let merchants = try tracker.unmatchedMerchants()

        #expect(merchants.map(\.transactionCount) == [1])
        #expect(merchants.map(\.spendCents) == [0])
    }

    @Test func nothingToDoWithNoStatements() throws {
        #expect(try tracker.unmatchedMerchants().isEmpty)
    }
}
