import Testing
import LoonieCore

/// Finding transactions: search across merchant, bank description, amount and
/// Category, and the All / Uncategorized / Transfers, Account and Category
/// filters.
@Suite("Transaction search and filters")
struct TransactionSearchTests {
    let tracker: LoonieTracker
    let dining: String

    init() throws {
        tracker = try LoonieTracker.inMemory()
        dining = try tracker.categoryID(named: "Dining")
        try tracker.addRules([
            .description(contains: "ZORBA", RuleActions(categoryID: dining, renameMerchantTo: "Zorba's")),
        ])
        try tracker.importStatement(Build.statement(for: Build.chequing, [
            Build.purchase("2026-02-03", "ZORBA TAVERNA #12", 4_512),
            Build.purchase("2026-02-04", "PLAKA CAFE", 1_234_56),
            Build.purchase("2026-02-05", "MYSTERY SHOP 99", 700),
        ]), from: Build.file("chequing.pdf"))
        try tracker.importStatement(Build.statement(for: Build.visa, [
            Build.purchase("2026-02-06", "ZORBA GRILL", 2_000),
            Build.cardPayment("2026-02-10", "PAYMENT FROM - *****01*2345", 50_000),
        ]), from: Build.file("visa.pdf"))
    }

    private func descriptions(_ filter: TransactionFilter) throws -> Set<String> {
        Set(try tracker.transactions(matching: filter).map(\.rawDescription))
    }

    // MARK: Search

    @Test func noFilterListsEverythingNewestFirst() throws {
        let all = try tracker.transactions(matching: TransactionFilter())
        let everything = try tracker.transactions()
        #expect(all.map(\.rawDescription) == everything.map(\.rawDescription))
        #expect(all.count == 5)
    }

    @Test func searchFindsTheMerchantNameIgnoringCase() throws {
        #expect(try descriptions(TransactionFilter(search: "zorba's")) == ["ZORBA TAVERNA #12", "ZORBA GRILL"])
    }

    @Test func searchFindsTheBankDescription() throws {
        #expect(try descriptions(TransactionFilter(search: "taverna #12")) == ["ZORBA TAVERNA #12"])
    }

    @Test func searchFindsTheCategoryName() throws {
        #expect(try descriptions(TransactionFilter(search: "dining")) == ["ZORBA TAVERNA #12", "ZORBA GRILL"])
        #expect(try descriptions(TransactionFilter(search: "uncategorized")) == ["PLAKA CAFE", "MYSTERY SHOP 99"])
    }

    @Test func searchFindsTheAmountWithOrWithoutDollarSignsAndCommas() throws {
        #expect(try descriptions(TransactionFilter(search: "45.12")) == ["ZORBA TAVERNA #12"])
        #expect(try descriptions(TransactionFilter(search: "$1,234.56")) == ["PLAKA CAFE"])
        #expect(try descriptions(TransactionFilter(search: "1234.56")) == ["PLAKA CAFE"])
        #expect(try descriptions(TransactionFilter(search: "500.00")) == ["PAYMENT FROM - *****01*2345"])
    }

    @Test func searchFindsACategorySetByHand() throws {
        try tracker.setCategory(dining, forTransaction: try tracker.transaction("PLAKA CAFE").id)

        #expect(try descriptions(TransactionFilter(search: "dining")).contains("PLAKA CAFE"))
    }

    @Test func searchFindsAMerchantNameSetByHand() throws {
        try tracker.setMerchantName("Corner bakery", forTransaction: try tracker.transaction("MYSTERY SHOP 99").id)

        #expect(try descriptions(TransactionFilter(search: "bakery")) == ["MYSTERY SHOP 99"])
    }

    @Test func aSearchThatMatchesNothingListsNothing() throws {
        #expect(try descriptions(TransactionFilter(search: "nothing like this")).isEmpty)
    }

    @Test func aBlankSearchListsEverything() throws {
        #expect(try tracker.transactions(matching: TransactionFilter(search: "   ")).count == 5)
    }

    // MARK: Filters

    @Test func uncategorizedListsOnlyUncategorized() throws {
        #expect(try descriptions(TransactionFilter(show: .uncategorized)) == ["PLAKA CAFE", "MYSTERY SHOP 99"])
    }

    @Test func transfersListsOnlyTransfers() throws {
        #expect(try descriptions(TransactionFilter(show: .transfers)) == ["PAYMENT FROM - *****01*2345"])
    }

    @Test func theAccountFilterListsOneAccount() throws {
        let visa = try #require(try tracker.accounts().first { $0.lastFour == Build.visa.lastFour })

        #expect(try descriptions(TransactionFilter(accountID: visa.id)) == ["ZORBA GRILL", "PAYMENT FROM - *****01*2345"])
    }

    @Test func accountsAreListedByName() throws {
        #expect(try tracker.accounts().map(\.name) == ["Basic Bank Account", "Scotia Momentum Visa"])
    }

    @Test func theCategoryFilterListsOneCategory() throws {
        #expect(try descriptions(TransactionFilter(categoryID: dining)) == ["ZORBA TAVERNA #12", "ZORBA GRILL"])
    }

    @Test func filtersAndSearchCombine() throws {
        let visa = try #require(try tracker.accounts().first { $0.lastFour == Build.visa.lastFour })

        #expect(try descriptions(TransactionFilter(search: "zorba", accountID: visa.id, categoryID: dining)) == ["ZORBA GRILL"])
        #expect(try descriptions(TransactionFilter(search: "zorba", show: .uncategorized)).isEmpty)
    }

    @Test func fixingAnUncategorizedTransactionTakesItOffTheUncategorizedList() throws {
        try tracker.setCategory(dining, forTransaction: try tracker.transaction("PLAKA CAFE").id)

        #expect(try descriptions(TransactionFilter(show: .uncategorized)) == ["MYSTERY SHOP 99"])
    }

    @Test func oneTransactionCanBeLookedUpById() throws {
        let listed = try tracker.transaction("ZORBA GRILL")

        #expect(try tracker.transaction(id: listed.id) == listed)
        #expect(try tracker.transaction(id: "nope") == nil)
    }
}
