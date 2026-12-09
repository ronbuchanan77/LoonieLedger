import Testing
import LoonieCore

/// Fixing a transaction by hand: its Category, merchant name and note. Hand
/// edits are stored apart from what the Rules say, so Rule re-runs never undo
/// them. The test merchants are made up so no Starter Rule matches them.
@Suite("Hand edits")
struct HandEditsTests {
    let tracker: LoonieTracker
    let dining: String
    let shopping: String
    let travel: String

    init() throws {
        tracker = try LoonieTracker.inMemory()
        dining = try tracker.categoryID(named: "Dining")
        shopping = try tracker.categoryID(named: "Shopping")
        travel = try tracker.categoryID(named: "Travel")
    }

    // MARK: Setting a Category by hand

    @Test func aCategorySetByHandIsShownAsSetByYou() throws {
        try tracker.importPurchases(["ZORBA TAVERNA"])
        let id = try tracker.transaction("ZORBA TAVERNA").id

        try tracker.setCategory(dining, forTransaction: id)

        let listed = try tracker.transaction("ZORBA TAVERNA")
        #expect(listed.category.id == dining)
        #expect(listed.categorySource == .setByHand)
    }

    @Test func aCategorySetByHandBeatsTheRules() throws {
        try tracker.addRule(.description(contains: "ZORBA", RuleActions(categoryID: dining)))
        try tracker.importPurchases(["ZORBA TAVERNA"])

        try tracker.setCategory(shopping, forTransaction: try tracker.transaction("ZORBA TAVERNA").id)

        #expect(try tracker.transaction("ZORBA TAVERNA").category.id == shopping)
    }

    @Test func aCategorySetByHandSurvivesRuleReRuns() throws {
        let rule = try tracker.addRule(.description(contains: "ZORBA", RuleActions(categoryID: dining)))
        try tracker.importPurchases(["ZORBA TAVERNA"])
        try tracker.setCategory(shopping, forTransaction: try tracker.transaction("ZORBA TAVERNA").id)

        try tracker.addRule(.description(contains: "TAVERNA", RuleActions(categoryID: travel)))
        try tracker.deleteRule(id: rule.id)

        let listed = try tracker.transaction("ZORBA TAVERNA")
        #expect(listed.category.id == shopping)
        #expect(listed.categorySource == .setByHand)
    }

    @Test func aCategorySetByHandSurvivesAnotherStatementBeingImported() throws {
        try tracker.importPurchases(["ZORBA TAVERNA"], file: "feb.pdf")
        try tracker.setCategory(travel, forTransaction: try tracker.transaction("ZORBA TAVERNA").id)

        try tracker.importStatement(
            Build.statement(from: "2026-03-01", to: "2026-03-31", [Build.purchase("2026-03-02", "ZORBA GRILL", 900)]),
            from: Build.file("mar.pdf")
        )

        #expect(try tracker.transaction("ZORBA TAVERNA").category.id == travel)
    }

    @Test func goingBackToWhatTheRulesSayRemovesTheHandEdit() throws {
        let rule = try tracker.addRule(.description(contains: "ZORBA", name: "Zorba is dining", RuleActions(categoryID: dining)))
        try tracker.importPurchases(["ZORBA TAVERNA"])
        let id = try tracker.transaction("ZORBA TAVERNA").id
        try tracker.setCategory(shopping, forTransaction: id)

        try tracker.resetCategory(forTransaction: id)

        let listed = try tracker.transaction("ZORBA TAVERNA")
        #expect(listed.category.id == dining)
        #expect(listed.categorySource == .rule(RuleReference(id: rule.id, name: "Zorba is dining")))
    }

    @Test func goingBackWhenNoRuleMatchesLeavesItUncategorized() throws {
        try tracker.importPurchases(["ZORBA TAVERNA"])
        let id = try tracker.transaction("ZORBA TAVERNA").id
        try tracker.setCategory(shopping, forTransaction: id)

        try tracker.resetCategory(forTransaction: id)

        let listed = try tracker.transaction("ZORBA TAVERNA")
        #expect(listed.category.id == Category.uncategorizedID)
        #expect(listed.categorySource == .noRule)
    }

    @Test func afterGoingBackLaterRuleChangesApplyAgain() throws {
        try tracker.importPurchases(["ZORBA TAVERNA"])
        let id = try tracker.transaction("ZORBA TAVERNA").id
        try tracker.setCategory(shopping, forTransaction: id)
        try tracker.resetCategory(forTransaction: id)

        try tracker.addRule(.description(contains: "ZORBA", RuleActions(categoryID: travel)))

        #expect(try tracker.transaction("ZORBA TAVERNA").category.id == travel)
    }

    @Test func settingACategoryLeavesOtherTransactionsAlone() throws {
        try tracker.importPurchases(["ZORBA TAVERNA", "ZORBA GRILL"])

        try tracker.setCategory(dining, forTransaction: try tracker.transaction("ZORBA TAVERNA").id)

        let other = try tracker.transaction("ZORBA GRILL")
        #expect(other.category.id == Category.uncategorizedID)
        #expect(other.categorySource == .noRule)
    }

    @Test func settingAnUnknownCategoryFails() throws {
        try tracker.importPurchases(["ZORBA TAVERNA"])
        let id = try tracker.transaction("ZORBA TAVERNA").id

        #expect(throws: HandEditError.unknownCategory("no-such-category")) {
            try tracker.setCategory("no-such-category", forTransaction: id)
        }
        #expect(try tracker.transaction("ZORBA TAVERNA").categorySource == .noRule)
    }

    @Test func editingAnUnknownTransactionFails() throws {
        #expect(throws: HandEditError.unknownTransaction("nope")) {
            try tracker.setCategory(dining, forTransaction: "nope")
        }
    }

    // MARK: Bulk Set Category

    @Test func settingTheCategoryOfSeveralTransactionsChangesThemAll() throws {
        try tracker.addRule(.description(contains: "GRILL", RuleActions(categoryID: shopping)))
        try tracker.importPurchases(["ZORBA TAVERNA", "ZORBA GRILL", "PLAKA CAFE"])
        let ids = try ["ZORBA TAVERNA", "ZORBA GRILL"].map { try tracker.transaction($0).id }

        try tracker.setCategory(dining, forTransactions: ids)

        for description in ["ZORBA TAVERNA", "ZORBA GRILL"] {
            let listed = try tracker.transaction(description)
            #expect(listed.category.id == dining)
            #expect(listed.categorySource == .setByHand)
        }
        #expect(try tracker.transaction("PLAKA CAFE").categorySource == .noRule)
    }

    @Test func aBulkSetWithAnUnknownTransactionChangesNothing() throws {
        try tracker.importPurchases(["ZORBA TAVERNA"])
        let id = try tracker.transaction("ZORBA TAVERNA").id

        #expect(throws: HandEditError.unknownTransaction("nope")) {
            try tracker.setCategory(dining, forTransactions: [id, "nope"])
        }
        #expect(try tracker.transaction("ZORBA TAVERNA").categorySource == .noRule)
    }

    // MARK: Why it has its Category

    @Test func theExplanationNamesTheRuleThatSetTheCategoryAndEveryMatchedRuleInOrder() throws {
        let rules = try tracker.addRules([
            .description(contains: "ZORBA", name: "Greek tag", RuleActions(addTags: ["greek"])),
            .description(contains: "ZORBA", name: "Zorba is dining", RuleActions(categoryID: dining)),
            .description(contains: "TAVERNA", name: "Taverna is travel", RuleActions(categoryID: travel)),
        ])
        try tracker.importPurchases(["ZORBA TAVERNA"])

        let why = try tracker.whyCategory(forTransaction: try tracker.transaction("ZORBA TAVERNA").id)

        #expect(why.category.id == dining)
        #expect(why.source == .rule(rules[1].reference))
        #expect(why.summary == "From Rule \"Zorba is dining\"")
        #expect(why.matchedRules == rules.map(\.reference))
        #expect(why.whatTheRulesSay == RulesCategory(category: why.category, source: .rule(rules[1].reference)))
    }

    @Test func theExplanationSaysYouSetItAndWhatTheRulesWouldSay() throws {
        let rule = try tracker.addRule(.description(contains: "ZORBA", name: "Zorba is dining", RuleActions(categoryID: dining)))
        try tracker.importPurchases(["ZORBA TAVERNA"])
        let id = try tracker.transaction("ZORBA TAVERNA").id
        try tracker.setCategory(shopping, forTransaction: id)

        let why = try tracker.whyCategory(forTransaction: id)

        #expect(why.category.id == shopping)
        #expect(why.source == .setByHand)
        #expect(why.summary == "You set this")
        #expect(why.matchedRules == [rule.reference])
        #expect(why.whatTheRulesSay.category.id == dining)
        #expect(why.whatTheRulesSay.source == .rule(rule.reference))
    }

    @Test func theExplanationSaysWhenNoRuleMatches() throws {
        try tracker.importPurchases(["ZORBA TAVERNA"])

        let why = try tracker.whyCategory(forTransaction: try tracker.transaction("ZORBA TAVERNA").id)

        #expect(why.category.id == Category.uncategorizedID)
        #expect(why.source == .noRule)
        #expect(why.summary == "No Rule matches")
        #expect(why.matchedRules.isEmpty)
        #expect(why.whatTheRulesSay.category.id == Category.uncategorizedID)
        #expect(why.whatTheRulesSay.source == .noRule)
    }

    @Test func aStarterRuleIsNamedAsTheReason() throws {
        try tracker.importStatement(Build.statement(for: Build.visa, [
            Build.cardPayment("2026-02-10", "PAYMENT FROM - *****01*2345", 50000),
        ]), from: Build.file())

        let listed = try tracker.transactions().first { $0.kind == .cardPayment }
        let why = try tracker.whyCategory(forTransaction: try #require(listed).id)

        #expect(why.category.id == Category.transferID)
        guard case .rule(let rule) = why.source else {
            Issue.record("Expected a Rule, got \(why.source)")
            return
        }
        #expect(why.matchedRules.first == rule)
    }

    // MARK: Merchant name and note

    @Test func editingTheMerchantNameShowsTheNewName() throws {
        try tracker.importPurchases(["ZORBA TAVERNA #12"])
        let id = try tracker.transaction("ZORBA TAVERNA #12").id

        try tracker.setMerchantName("Zorba's", forTransaction: id)

        let listed = try tracker.transaction("ZORBA TAVERNA #12")
        #expect(listed.merchantName == "Zorba's")
        #expect(listed.isMerchantNameSetByHand)
    }

    @Test func aMerchantNameSetByHandBeatsARuleRenameAndSurvivesReRuns() throws {
        try tracker.addRule(.description(contains: "ZORBA", RuleActions(renameMerchantTo: "Zorba Taverna")))
        try tracker.importPurchases(["ZORBA TAVERNA #12"])
        let id = try tracker.transaction("ZORBA TAVERNA #12").id

        try tracker.setMerchantName("Our Greek place", forTransaction: id)
        try tracker.addRule(.description(contains: "TAVERNA", RuleActions(renameMerchantTo: "Something else")))

        #expect(try tracker.transaction("ZORBA TAVERNA #12").merchantName == "Our Greek place")
    }

    @Test func clearingTheMerchantNameGoesBackToWhatTheRulesSay() throws {
        try tracker.addRule(.description(contains: "ZORBA", RuleActions(renameMerchantTo: "Zorba Taverna")))
        try tracker.importPurchases(["ZORBA TAVERNA #12"])
        let id = try tracker.transaction("ZORBA TAVERNA #12").id
        try tracker.setMerchantName("Our Greek place", forTransaction: id)

        try tracker.setMerchantName("  ", forTransaction: id)

        let listed = try tracker.transaction("ZORBA TAVERNA #12")
        #expect(listed.merchantName == "Zorba Taverna")
        #expect(!listed.isMerchantNameSetByHand)
    }

    @Test func aNoteIsKeptTrimmedAndSurvivesReRuns() throws {
        try tracker.importPurchases(["ZORBA TAVERNA"])
        let id = try tracker.transaction("ZORBA TAVERNA").id

        try tracker.setNote("  Anniversary dinner \n", forTransaction: id)
        try tracker.addRule(.description(contains: "ZORBA", RuleActions(categoryID: dining)))

        #expect(try tracker.transaction("ZORBA TAVERNA").note == "Anniversary dinner")
    }

    @Test func anEmptyNoteRemovesIt() throws {
        try tracker.importPurchases(["ZORBA TAVERNA"])
        let id = try tracker.transaction("ZORBA TAVERNA").id
        try tracker.setNote("Anniversary dinner", forTransaction: id)

        try tracker.setNote("", forTransaction: id)

        #expect(try tracker.transaction("ZORBA TAVERNA").note == nil)
    }
}
