import Testing
import LoonieCore
import StatementReader

/// Excluding: taking transactions that aren't the user's own spending out of
/// Spend, with an Exclusion Reason, by hand or by a Rule, and putting them
/// back. The test merchants are made up so no Starter Rule matches them,
/// except where a Starter Rule's Category is wanted (Loblaws → Groceries).
@Suite("Excluding")
struct ExcludingTests {
    let tracker: LoonieTracker
    let dining: String

    static let february = SpendPeriod.month(StatementMonth(iso: "2026-02")!)

    init() throws {
        tracker = try LoonieTracker.inMemory()
        dining = try tracker.categoryID(named: "Dining")
    }

    // MARK: Excluding by hand

    @Test func excludingByHandRecordsTheReasonAndNote() throws {
        try tracker.importPurchases(["ZORBA TAVERNA"])

        try tracker.exclude(transaction: try tracker.transaction("ZORBA TAVERNA").id,
                            reason: .workExpense, note: "Calgary trip")

        #expect(try tracker.transaction("ZORBA TAVERNA").exclusion
                == Exclusion(reason: .workExpense, note: "Calgary trip", by: .hand))
    }

    @Test func aBlankNoteIsNoNote() throws {
        try tracker.importPurchases(["ZORBA TAVERNA"])

        try tracker.exclude(transaction: try tracker.transaction("ZORBA TAVERNA").id, reason: .notMine, note: "  ")

        #expect(try tracker.transaction("ZORBA TAVERNA").exclusion?.note == nil)
    }

    @Test func anExcludedTransactionKeepsItsCategoryAndTags() throws {
        try tracker.addRule(.description(contains: "ZORBA", RuleActions(categoryID: dining, addTags: ["greek"])))
        try tracker.importPurchases(["ZORBA TAVERNA"])

        try tracker.exclude(transaction: try tracker.transaction("ZORBA TAVERNA").id, reason: .paidBack)

        let listed = try tracker.transaction("ZORBA TAVERNA")
        #expect(listed.category.id == dining)
        #expect(listed.tags == ["greek"])
        #expect(listed.exclusion?.reason == .paidBack)
    }

    @Test func excludingByHandSurvivesRuleReRuns() throws {
        try tracker.importPurchases(["ZORBA TAVERNA"])
        try tracker.exclude(transaction: try tracker.transaction("ZORBA TAVERNA").id, reason: .other, note: "Gift")

        let rule = try tracker.addRule(.description(contains: "ZORBA", RuleActions(categoryID: dining)))
        try tracker.deleteRule(id: rule.id)

        #expect(try tracker.transaction("ZORBA TAVERNA").exclusion == Exclusion(reason: .other, note: "Gift", by: .hand))
    }

    @Test func excludingByHandBeatsARulesExclusion() throws {
        try tracker.addRule(.description(contains: "ZORBA", RuleActions(exclude: .workExpense)))
        try tracker.importPurchases(["ZORBA TAVERNA"])

        try tracker.exclude(transaction: try tracker.transaction("ZORBA TAVERNA").id, reason: .notMine, note: "Sister's")

        #expect(try tracker.transaction("ZORBA TAVERNA").exclusion
                == Exclusion(reason: .notMine, note: "Sister's", by: .hand))
    }

    @Test func excludingAnUnknownTransactionChangesNothing() throws {
        try tracker.importPurchases(["ZORBA TAVERNA", "PLAKA CAFE"])
        let id = try tracker.transaction("ZORBA TAVERNA").id

        #expect(throws: HandEditError.unknownTransaction("nope")) {
            try tracker.exclude(transactions: [id, "nope"], reason: .workExpense)
        }
        #expect(try tracker.transaction("ZORBA TAVERNA").exclusion == nil)
    }

    // MARK: Putting back

    @Test func puttingBackReturnsAHandExclusionToSpend() throws {
        try tracker.importPurchases(["ZORBA TAVERNA"])
        let id = try tracker.transaction("ZORBA TAVERNA").id
        try tracker.exclude(transaction: id, reason: .workExpense)

        try tracker.putBack(transaction: id)

        #expect(try tracker.transaction("ZORBA TAVERNA").exclusion == nil)
        #expect(try tracker.spendByCategory(in: Self.february).totalCents == 1000)
    }

    // MARK: Excluding by Rule

    @Test func aRulesExclusionNamesTheRule() throws {
        let rule = try tracker.addRule(.description(contains: "ZORBA", name: "Zorba is work", RuleActions(exclude: .workExpense)))
        try tracker.importPurchases(["ZORBA TAVERNA"])

        #expect(try tracker.transaction("ZORBA TAVERNA").exclusion
                == Exclusion(reason: .workExpense, note: nil, by: .rule(RuleReference(id: rule.id, name: "Zorba is work"))))
    }

    @Test func puttingBackARulesExclusionStaysPutBackAfterReRuns() throws {
        try tracker.addRule(.description(contains: "ZORBA", RuleActions(exclude: .workExpense)))
        try tracker.importPurchases(["ZORBA TAVERNA"])
        let id = try tracker.transaction("ZORBA TAVERNA").id

        try tracker.putBack(transaction: id)
        let other = try tracker.addRule(.description(contains: "TAVERNA", RuleActions(categoryID: dining)))
        try tracker.deleteRule(id: other.id)
        try tracker.importStatement(
            Build.statement(from: "2026-03-01", to: "2026-03-31", [Build.purchase("2026-03-02", "ZORBA GRILL", 900)]),
            from: Build.file("mar.pdf")
        )

        #expect(try tracker.transaction("ZORBA TAVERNA").exclusion == nil)
        #expect(try tracker.transaction("ZORBA GRILL").exclusion?.reason == .workExpense)
    }

    @Test func excludingAgainAfterPuttingBackWorks() throws {
        try tracker.addRule(.description(contains: "ZORBA", RuleActions(exclude: .workExpense)))
        try tracker.importPurchases(["ZORBA TAVERNA"])
        let id = try tracker.transaction("ZORBA TAVERNA").id
        try tracker.putBack(transaction: id)

        try tracker.exclude(transaction: id, reason: .paidBack)

        #expect(try tracker.transaction("ZORBA TAVERNA").exclusion == Exclusion(reason: .paidBack, note: nil, by: .hand))
    }

    // MARK: Bulk

    @Test func excludingSeveralAtOnceGivesThemAllOneReasonAndNote() throws {
        try tracker.importPurchases(["ZORBA TAVERNA", "PLAKA CAFE", "MYSTERY SHOP"])
        let ids = try ["ZORBA TAVERNA", "PLAKA CAFE"].map { try tracker.transaction($0).id }

        try tracker.exclude(transactions: ids, reason: .workExpense, note: "Calgary trip")

        let work = Exclusion(reason: .workExpense, note: "Calgary trip", by: .hand)
        #expect(try tracker.transaction("ZORBA TAVERNA").exclusion == work)
        #expect(try tracker.transaction("PLAKA CAFE").exclusion == work)
        #expect(try tracker.transaction("MYSTERY SHOP").exclusion == nil)
    }

    @Test func puttingBackSeveralAtOnce() throws {
        try tracker.importPurchases(["ZORBA TAVERNA", "PLAKA CAFE"])
        let ids = try ["ZORBA TAVERNA", "PLAKA CAFE"].map { try tracker.transaction($0).id }
        try tracker.exclude(transactions: ids, reason: .workExpense)

        try tracker.putBack(transactions: ids)

        #expect(try tracker.transactions().allSatisfy { $0.exclusion == nil })
    }

    // MARK: Never counted in Spend

    @Test func excludedTransactionsAreLeftOutOfEverySpendFigure() throws {
        try tracker.addRule(.description(contains: "ZORBA", RuleActions(categoryID: dining)))
        try tracker.importStatement(Build.statement(from: "2026-01-01", to: "2026-02-28", [
            Build.purchase("2026-01-20", "ZORBA TAVERNA", 3000),
            Build.purchase("2026-02-03", "ZORBA TAVERNA", 4000),
            Build.purchase("2026-02-04", "ZORBA GRILL", 2500),
        ]), from: Build.file())
        let excluded = try #require(try tracker.transactions().first { $0.amountCents == 4000 })
        let lastJanuary = try #require(try tracker.transactions().first { $0.amountCents == 3000 })

        try tracker.exclude(transactions: [excluded.id, lastJanuary.id], reason: .workExpense)

        let byCategory = try tracker.spendByCategory(in: Self.february)
        #expect(byCategory.totalCents == 2500)
        #expect(byCategory.previousTotalCents == 0)
        #expect(byCategory.items.map(\.spendCents) == [2500])
        let byMerchant = try tracker.spendByMerchant(in: Self.february, categoryID: dining)
        #expect(byMerchant.items.map(\.name) == ["Zorba Grill"])
        let february = StatementMonth(iso: "2026-02")!
        #expect(try tracker.spendByMonth(months: 2, endingWith: february).map(\.spendCents) == [0, 2500])
        #expect(try tracker.spendTransactions(in: Self.february, categoryID: dining).map(\.amountCents) == [2500])
        #expect(try tracker.statements().map(\.spendCents) == [2500])
    }

    @Test func theMerchantsTransactionsCanIncludeTheExcludedOnes() throws {
        try tracker.addRule(.description(contains: "ZORBA", RuleActions(categoryID: dining, renameMerchantTo: "Zorba")))
        try tracker.importStatement(Build.statement([
            Build.purchase("2026-02-03", "ZORBA TAVERNA", 4000),
            Build.purchase("2026-02-04", "ZORBA GRILL", 2500),
        ]), from: Build.file())
        try tracker.exclude(transaction: try tracker.transaction("ZORBA TAVERNA").id, reason: .workExpense)

        let listed = try tracker.spendTransactions(in: Self.february, categoryID: dining, merchant: "Zorba",
                                                   includingExcluded: true)

        #expect(listed.map(\.rawDescription) == ["ZORBA GRILL", "ZORBA TAVERNA"])
    }

    // MARK: The Excluded list

    @Test func theExcludedListGroupsEverythingExcludedByMonthNewestFirst() throws {
        let rule = try tracker.addRule(.description(contains: "LINKEDIN", name: "LinkedIn is work", RuleActions(exclude: .workExpense)))
        try tracker.importStatement(Build.statement(for: Build.visa, from: "2026-01-01", to: "2026-02-28", [
            Build.purchase("2026-01-10", "LINKEDIN PREMIUM", 3999),
            Build.purchase("2026-02-03", "ZORBA TAVERNA", 4000),
            Build.purchase("2026-02-05", "PLAKA CAFE", 1500),
            Build.purchase("2026-02-06", "MYSTERY SHOP", 700),
        ]), from: Build.file())
        try tracker.exclude(transactions: [try tracker.transaction("ZORBA TAVERNA").id, try tracker.transaction("PLAKA CAFE").id],
                            reason: .paidBack, note: "Split with Sam")

        let months = try tracker.excludedTransactions()

        #expect(months.map(\.month.iso) == ["2026-02", "2026-01"])
        #expect(months.map(\.totalCents) == [5500, 3999])
        #expect(months[0].transactions.map(\.rawDescription) == ["PLAKA CAFE", "ZORBA TAVERNA"])
        #expect(months[0].transactions.map(\.exclusion?.by) == [.hand, .hand])
        #expect(months[1].transactions.map(\.exclusion?.by) == [.rule(RuleReference(id: rule.id, name: "LinkedIn is work"))])
    }

    @Test func aPutBackTransactionLeavesTheExcludedList() throws {
        try tracker.importPurchases(["ZORBA TAVERNA"])
        let id = try tracker.transaction("ZORBA TAVERNA").id
        try tracker.exclude(transaction: id, reason: .workExpense)

        try tracker.putBack(transaction: id)

        #expect(try tracker.excludedTransactions().isEmpty)
    }

    // MARK: The Excluded total

    @Test func theExcludedTotalCoversWhatIsOnScreen() throws {
        try tracker.addRule(.description(contains: "ZORBA", RuleActions(categoryID: dining, renameMerchantTo: "Zorba")))
        try tracker.importStatement(Build.statement(from: "2026-01-01", to: "2026-02-28", [
            Build.purchase("2026-01-20", "ZORBA TAVERNA", 3000),
            Build.purchase("2026-02-03", "ZORBA TAVERNA", 4000),
            Build.purchase("2026-02-04", "PLAKA CAFE", 2500),
            Build.purchase("2026-02-05", "POS Purchase LOBLAWS #1032", 6000),
            Build.purchase("2026-02-06", "MYSTERY SHOP", 700),
        ]), from: Build.file())
        try tracker.exclude(
            transactions: try tracker.transactions().filter { $0.rawDescription != "MYSTERY SHOP" }.map(\.id),
            reason: .workExpense
        )
        try tracker.setCategory(dining, forTransaction: try tracker.transaction("PLAKA CAFE").id)

        #expect(try tracker.excludedTotal(in: Self.february) == ExcludedTotal(cents: 12500, transactionCount: 3))
        #expect(try tracker.excludedTotal(in: Self.february, categoryID: dining)
                == ExcludedTotal(cents: 6500, transactionCount: 2))
        #expect(try tracker.excludedTotal(in: Self.february, categoryID: dining, merchant: "Zorba")
                == ExcludedTotal(cents: 4000, transactionCount: 1))
        #expect(try tracker.excludedTotal(in: SpendPeriod(from: StatementMonth(iso: "2026-01")!, through: StatementMonth(iso: "2026-02")!))
                == ExcludedTotal(cents: 15500, transactionCount: 4))
    }

    @Test func transfersAreNotPartOfTheExcludedTotal() throws {
        try tracker.importStatement(Build.statement(for: Build.visa, [
            Build.cardPayment("2026-02-06", "PAYMENT FROM - *****23*2345", 50000),
        ]), from: Build.file())
        try tracker.exclude(transaction: try tracker.transaction("PAYMENT FROM - *****23*2345").id, reason: .other)

        #expect(try tracker.excludedTotal(in: Self.february) == ExcludedTotal(cents: 0, transactionCount: 0))
    }

    // MARK: The Excluded filter

    @Test func theExcludedFilterListsOnlyExcludedTransactions() throws {
        try tracker.addRule(.description(contains: "LINKEDIN", RuleActions(exclude: .workExpense)))
        try tracker.importPurchases(["ZORBA TAVERNA", "PLAKA CAFE", "LINKEDIN PREMIUM"])
        try tracker.exclude(transaction: try tracker.transaction("ZORBA TAVERNA").id, reason: .notMine)

        let listed = try tracker.transactions(matching: TransactionFilter(show: .excluded))

        #expect(Set(listed.map(\.rawDescription)) == ["ZORBA TAVERNA", "LINKEDIN PREMIUM"])
    }
}
