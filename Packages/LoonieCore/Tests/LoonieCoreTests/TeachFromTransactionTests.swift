import Testing
import LoonieCore

/// Teaching the app from a transaction: "Create a Rule from this…", "Do the
/// same for every <merchant>?" and Create Rule… on a merchant no Rule
/// matches all start from a draft filled in with the merchant and Category.
/// The test merchants are made up so no Starter Rule matches them.
@Suite("Teaching the app from a transaction")
struct TeachFromTransactionTests {
    let tracker: LoonieTracker
    let dining: String
    let shopping: String

    init() throws {
        tracker = try LoonieTracker.inMemory()
        dining = try tracker.categoryID(named: "Dining")
        shopping = try tracker.categoryID(named: "Shopping")
    }

    // MARK: From a transaction

    @Test func aDraftFromATransactionMatchesItsMerchantAndSetsItsCategory() throws {
        try tracker.importPurchases(["ZORBA TAVERNA #12"])
        let id = try tracker.transaction("ZORBA TAVERNA #12").id
        try tracker.setCategory(dining, forTransaction: id)

        let draft = try tracker.ruleDraft(fromTransaction: id)

        #expect(draft.conditions == [.merchantName(.isAnyOf(["Zorba Taverna"]))])
        #expect(draft.actions == RuleActions(categoryID: dining))
        #expect(draft.name == "Zorba Taverna is Dining")
        #expect(draft.isEnabled)
        #expect(draft.appliesTo == .allStatements)
    }

    @Test func aDraftFromAnUncategorizedTransactionLeavesTheCategoryForTheUser() throws {
        try tracker.importPurchases(["ZORBA TAVERNA #12"])

        let draft = try tracker.ruleDraft(fromTransaction: try tracker.transaction("ZORBA TAVERNA #12").id)

        #expect(draft.conditions == [.merchantName(.isAnyOf(["Zorba Taverna"]))])
        #expect(draft.actions.categoryID == nil)
        #expect(draft.name == "Zorba Taverna")
    }

    @Test func aDraftMatchesTheCleanedMerchantEvenWhenTheUserRenamedIt() throws {
        try tracker.importPurchases(["ZORBA TAVERNA #12"])
        let id = try tracker.transaction("ZORBA TAVERNA #12").id
        try tracker.setMerchantName("Zorba's", forTransaction: id)

        let draft = try tracker.ruleDraft(fromTransaction: id)

        #expect(draft.conditions == [.merchantName(.isAnyOf(["Zorba Taverna"]))])
    }

    @Test func aDraftFromAnUnknownTransactionThrows() throws {
        #expect(throws: HandEditError.unknownTransaction("nope")) {
            try tracker.ruleDraft(fromTransaction: "nope")
        }
    }

    // MARK: For a merchant no Rule matches

    @Test func aDraftForAnUnmatchedMerchantMatchesItsName() throws {
        try tracker.importPurchases(["MEZES"])
        let merchant = try #require(try tracker.unmatchedMerchants().first)

        let draft = try tracker.ruleDraft(forMerchant: merchant.merchantName)

        #expect(draft.conditions == [.merchantName(.isAnyOf(["Mezes"]))])
        #expect(draft.actions.categoryID == nil)
        #expect(draft.name == "Mezes")
    }

    @Test func aDraftForAMerchantProposesTheCategoryTheUserGaveItMostOften() throws {
        try tracker.importPurchases(["MEZES", "MEZES", "MEZES", "MEZES"])
        let ids = try tracker.transactions().map(\.id)
        try tracker.setCategory(dining, forTransactions: Array(ids.prefix(2)))
        try tracker.setCategory(shopping, forTransaction: ids[2])

        let draft = try tracker.ruleDraft(forMerchant: "Mezes")

        #expect(draft.actions.categoryID == dining)
        #expect(draft.name == "Mezes is Dining")
    }

    // MARK: Saving the draft

    @Test func savingTheDraftSortsTheMerchantsOtherTransactionsButKeepsHandSetCategories() throws {
        try tracker.importStatement(Build.statement(for: Build.visa, [
            Build.purchase("2026-02-02", "ZORBA TAVERNA #12", 4500),
            Build.purchase("2026-02-09", "ZORBA TAVERNA #7", 3000),
            Build.purchase("2026-02-16", "ZORBA TAVERNA #12", 2500),
            Build.purchase("2026-02-03", "MEZES", 8000),
        ]), from: Build.file())
        let taught = try tracker.transactions().first { $0.amountCents == 4500 }!.id
        let keptByHand = try tracker.transactions().first { $0.amountCents == 2500 }!.id
        try tracker.setCategory(shopping, forTransaction: keptByHand)
        try tracker.setCategory(dining, forTransaction: taught)

        let draft = try tracker.ruleDraft(fromTransaction: taught)
        let preview = try tracker.previewRule(draft)
        try tracker.addRule(draft)

        let byAmount = Dictionary(uniqueKeysWithValues: try tracker.transactions().map { ($0.amountCents, $0) })
        #expect(byAmount[3000]?.category.id == dining)
        #expect(byAmount[3000]?.categorySource == .rule(RuleReference(id: try tracker.rules()[0].id, name: draft.name)))
        #expect(byAmount[2500]?.category.id == shopping)
        #expect(byAmount[2500]?.categorySource == .setByHand)
        #expect(byAmount[8000]?.category.id == Category.uncategorizedID)
        #expect(preview.matchCount == 3)
        #expect(preview.changes.map(\.transactionID) == [byAmount[3000]!.id])
        #expect(preview.setByHandCount == 2)
        #expect(try tracker.unmatchedMerchants().map(\.merchantName) == ["Mezes"])
    }
}
