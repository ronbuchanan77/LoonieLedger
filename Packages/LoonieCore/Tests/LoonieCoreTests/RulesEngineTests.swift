import Testing
import LoonieCore

/// The Rules engine, through the Core: Rules run on import, top to bottom.
/// The test merchants here are made up so no Starter Rule matches them.
@Suite("Rules engine")
struct RulesEngineTests {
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

    // MARK: Order and combining

    @Test func aMatchingRuleSetsTheCategoryAndIsNamedAsTheReason() throws {
        let rule = try tracker.addRule(.description(contains: "ZORBA", name: "Zorba is dining", RuleActions(categoryID: dining)))

        try tracker.importPurchases(["ZORBA TAVERNA #12"])

        let listed = try tracker.transaction("ZORBA TAVERNA #12")
        #expect(listed.category.name == "Dining")
        #expect(listed.categorySource == .rule(RuleReference(id: rule.id, name: "Zorba is dining")))
        #expect(listed.matchedRules == [RuleReference(id: rule.id, name: "Zorba is dining")])
    }

    @Test func newRulesGoToTheTopOfTheList() throws {
        let first = try tracker.addRule(.description(contains: "A", RuleActions(categoryID: dining)))
        let second = try tracker.addRule(.description(contains: "B", RuleActions(categoryID: dining)))

        let order = try tracker.rules().map(\.id)
        #expect(Array(order.prefix(2)) == [second.id, first.id])
    }

    @Test func theFirstRuleThatSetsACategoryWins() throws {
        let rules = try tracker.addRules([
            .description(contains: "ZORBA", name: "Tags only", RuleActions(addTags: ["greek"])),
            .description(contains: "ZORBA", name: "Dining", RuleActions(categoryID: dining)),
            .description(contains: "ZORBA", name: "Shopping", RuleActions(categoryID: shopping)),
        ])

        try tracker.importPurchases(["ZORBA TAVERNA"])

        let listed = try tracker.transaction("ZORBA TAVERNA")
        #expect(listed.category.id == dining)
        #expect(listed.categorySource == .rule(RuleReference(id: rules[1].id, name: "Dining")))
        #expect(listed.matchedRules.map(\.id) == rules.map(\.id))
    }

    @Test func ruleOrderDecidesWhichCategoryWins() throws {
        try tracker.addRules([
            .description(contains: "TAVERNA", RuleActions(categoryID: travel)),
            .description(contains: "ZORBA", RuleActions(categoryID: dining)),
        ])

        try tracker.importPurchases(["ZORBA TAVERNA", "ZORBA GRILL"])

        #expect(try tracker.transaction("ZORBA TAVERNA").category.id == travel)
        #expect(try tracker.transaction("ZORBA GRILL").category.id == dining)
    }

    @Test func tagsFromEveryMatchingRuleAddUp() throws {
        try tracker.addRules([
            .description(contains: "ZORBA", RuleActions(categoryID: dining, addTags: ["greek", "date-night"])),
            .description(contains: "TAVERNA", RuleActions(addTags: ["date-night", "#Vacation 2026"])),
            .description(contains: "NOWHERE", RuleActions(addTags: ["never"])),
        ])

        try tracker.importPurchases(["ZORBA TAVERNA"])

        #expect(try tracker.transaction("ZORBA TAVERNA").tags == ["date-night", "greek", "vacation-2026"])
    }

    @Test func theFirstRenameWins() throws {
        try tracker.addRules([
            .description(contains: "TAVERNA", RuleActions(renameMerchantTo: "Zorba's")),
            .description(contains: "ZORBA", RuleActions(renameMerchantTo: "Something else")),
        ])

        try tracker.importPurchases(["ZORBA TAVERNA #12", "ZORBA GRILL"])

        #expect(try tracker.transaction("ZORBA TAVERNA #12").merchantName == "Zorba's")
        #expect(try tracker.transaction("ZORBA GRILL").merchantName == "Something else")
    }

    @Test func theFirstExcludeWinsAndNamesTheRule() throws {
        let rules = try tracker.addRules([
            .description(contains: "LINKEDIN", name: "LinkedIn is work", RuleActions(exclude: .workExpense)),
            .description(contains: "LINKEDIN", name: "Not mine", RuleActions(exclude: .notMine)),
        ])

        try tracker.importPurchases(["LINKEDIN P8812 LNKD.IN", "ZORBA GRILL"])

        let excluded = try tracker.transaction("LINKEDIN P8812 LNKD.IN")
        #expect(excluded.exclusion == Exclusion(reason: .workExpense, note: nil,
                                                by: .rule(RuleReference(id: rules[0].id, name: "LinkedIn is work"))))
        #expect(try tracker.transaction("ZORBA GRILL").exclusion == nil)
    }

    @Test func anExcludedTransactionKeepsItsCategory() throws {
        try tracker.addRule(.description(contains: "ZORBA", RuleActions(categoryID: dining, exclude: .paidBack)))

        try tracker.importPurchases(["ZORBA TAVERNA"])

        let listed = try tracker.transaction("ZORBA TAVERNA")
        #expect(listed.category.id == dining)
        #expect(listed.exclusion?.reason == .paidBack)
    }

    @Test func stopEndsThePass() throws {
        let rules = try tracker.addRules([
            .description(contains: "ZORBA", RuleActions(addTags: ["greek"]), stop: true),
            .description(contains: "ZORBA", RuleActions(categoryID: dining, addTags: ["food"])),
        ])

        try tracker.importPurchases(["ZORBA TAVERNA"])

        let listed = try tracker.transaction("ZORBA TAVERNA")
        #expect(listed.category.id == Category.uncategorizedID)
        #expect(listed.categorySource == .noRule)
        #expect(listed.tags == ["greek"])
        #expect(listed.matchedRules.map(\.id) == [rules[0].id])
    }

    @Test func stopOnlyAppliesWhenTheRuleMatches() throws {
        try tracker.addRules([
            .description(contains: "NOWHERE", RuleActions(addTags: ["never"]), stop: true),
            .description(contains: "ZORBA", RuleActions(categoryID: dining)),
        ])

        try tracker.importPurchases(["ZORBA TAVERNA"])

        #expect(try tracker.transaction("ZORBA TAVERNA").category.id == dining)
    }

    @Test func aRuleThatIsOffIsSkipped() throws {
        try tracker.addRules([
            .description(contains: "ZORBA", RuleActions(categoryID: shopping, addTags: ["off"]), stop: true, enabled: false),
            .description(contains: "ZORBA", RuleActions(categoryID: dining)),
        ])

        try tracker.importPurchases(["ZORBA TAVERNA"])

        let listed = try tracker.transaction("ZORBA TAVERNA")
        #expect(listed.category.id == dining)
        #expect(listed.tags.isEmpty)
        #expect(listed.matchedRules.count == 1)
    }

    @Test func aRuleThatIsOffIsListedAsOff() throws {
        let rule = try tracker.addRule(.description(contains: "ZORBA", RuleActions(categoryID: dining), enabled: false))

        #expect(try tracker.rules().first { $0.id == rule.id }?.isEnabled == false)
    }

    // MARK: When Rules run

    @Test func aNewRuleSortsTransactionsAlreadyImported() throws {
        try tracker.importPurchases(["ZORBA TAVERNA"])
        #expect(try tracker.transaction("ZORBA TAVERNA").category.id == Category.uncategorizedID)

        try tracker.addRule(.description(contains: "ZORBA", RuleActions(categoryID: dining)))

        #expect(try tracker.transaction("ZORBA TAVERNA").category.id == dining)
    }

    @Test func aFutureStatementsOnlyRuleLeavesHistoryAlone() throws {
        try tracker.importPurchases(["ZORBA TAVERNA"], file: "feb.pdf")

        var draft = RuleDraft.description(contains: "ZORBA", RuleActions(categoryID: dining))
        draft.appliesTo = .futureStatementsOnly
        let rule = try tracker.addRule(draft)
        try tracker.importStatement(Build.statement(from: "2026-03-01", to: "2026-03-31", [
            Build.purchase("2026-03-02", "ZORBA GRILL", 2500),
        ]), from: Build.file("mar.pdf"))

        #expect(rule.appliesTo == .futureStatementsOnly)
        #expect(try tracker.transaction("ZORBA TAVERNA").category.id == Category.uncategorizedID)
        #expect(try tracker.transaction("ZORBA GRILL").category.id == dining)
    }

    @Test func deletingARuleSortsTransactionsAgain() throws {
        let rule = try tracker.addRule(.description(contains: "ZORBA", RuleActions(categoryID: dining, addTags: ["greek"])))
        try tracker.importPurchases(["ZORBA TAVERNA"])

        try tracker.deleteRule(id: rule.id)

        let listed = try tracker.transaction("ZORBA TAVERNA")
        #expect(listed.category.id == Category.uncategorizedID)
        #expect(listed.tags.isEmpty)
        #expect(listed.matchedRules.isEmpty)
        #expect(try tracker.rules().allSatisfy { $0.id != rule.id })
    }

    @Test func aRuleIsListedAsItWasSaved() throws {
        let draft = RuleDraft(
            name: "Weekend dinners out",
            match: .any,
            conditions: [
                .merchantName(.isAnyOf(["Zorba", "Mezes"])),
                .rawDescription(.matchesPattern("^TAVERNA [0-9]+")),
                .amount(.between(1000, 5000)),
                .dayOfWeek(.weekend),
            ],
            actions: RuleActions(categoryID: dining, addTags: ["date-night"], renameMerchantTo: "Zorba", exclude: .other),
            stopsProcessing: true
        )

        let saved = try tracker.addRule(draft)

        let listed = try #require(try tracker.rules().first { $0.id == saved.id })
        #expect(listed == saved)
        #expect(listed.name == draft.name)
        #expect(listed.match == .any)
        #expect(listed.conditions == draft.conditions)
        #expect(listed.actions == draft.actions)
        #expect(listed.stopsProcessing)
        #expect(listed.isEnabled)
        #expect(listed.appliesTo == .allStatements)
        #expect(!listed.isStarter)
        #expect(listed.starterKey == nil)
    }

    // MARK: Conditions

    @Test func textConditionsIgnoreCase() throws {
        try tracker.addRules([
            RuleDraft(name: "is any of", conditions: [.merchantName(.isAnyOf(["zorba taverna", "Mezes"]))],
                      actions: RuleActions(addTags: ["is-any-of"])),
            RuleDraft(name: "starts with", conditions: [.merchantName(.startsWith(["zor"]))],
                      actions: RuleActions(addTags: ["starts-with"])),
            RuleDraft(name: "contains", conditions: [.rawDescription(.contains(["taverna #"]))],
                      actions: RuleActions(addTags: ["contains"])),
            RuleDraft(name: "pattern", conditions: [.rawDescription(.matchesPattern("#[0-9]{2}$"))],
                      actions: RuleActions(addTags: ["pattern"])),
        ])

        try tracker.importPurchases(["ZORBA TAVERNA #12", "MEZES #7", "THE ZORBA"])

        #expect(try tracker.transaction("ZORBA TAVERNA #12").tags == ["contains", "is-any-of", "pattern", "starts-with"])
        #expect(try tracker.transaction("MEZES #7").tags == ["is-any-of"])
        #expect(try tracker.transaction("THE ZORBA").tags.isEmpty)
    }

    @Test func merchantConditionsMatchTheCleanedNameNotARename() throws {
        try tracker.addRules([
            .description(contains: "ZORBA", RuleActions(renameMerchantTo: "Mezes")),
            RuleDraft(name: "Mezes", conditions: [.merchantName(.isAnyOf(["Mezes"]))], actions: RuleActions(addTags: ["renamed"])),
            RuleDraft(name: "Zorba", conditions: [.merchantName(.isAnyOf(["Zorba Taverna"]))], actions: RuleActions(addTags: ["cleaned"])),
        ])

        try tracker.importPurchases(["ZORBA TAVERNA #12"])

        #expect(try tracker.transaction("ZORBA TAVERNA #12").tags == ["cleaned"])
    }

    @Test func amountConditionsCompareTheSizeOfTheAmount() throws {
        try tracker.addRules([
            RuleDraft(name: "exactly", conditions: [.amount(.exactly(1000))], actions: RuleActions(addTags: ["exactly"])),
            RuleDraft(name: "over", conditions: [.amount(.over(1000))], actions: RuleActions(addTags: ["over"])),
            RuleDraft(name: "under", conditions: [.amount(.under(1001))], actions: RuleActions(addTags: ["under"])),
            RuleDraft(name: "between", conditions: [.amount(.between(1001, 1002))], actions: RuleActions(addTags: ["between"])),
        ])

        try tracker.importStatement(Build.statement(for: Build.visa, [
            Build.purchase("2026-02-02", "ZORBA A", 1000),
            Build.purchase("2026-02-03", "ZORBA B", 1001),
            Build.purchase("2026-02-04", "ZORBA C", 1003),
            Build.refund("2026-02-05", "ZORBA D", 1002),
        ]), from: Build.file())

        #expect(try tracker.transaction("ZORBA A").tags == ["exactly", "under"])
        #expect(try tracker.transaction("ZORBA B").tags == ["between", "over"])
        #expect(try tracker.transaction("ZORBA C").tags == ["over"])
        #expect(try tracker.transaction("ZORBA D").tags == ["between", "over"])
    }

    @Test func dayOfWeekConditionsTellWeekdaysFromWeekends() throws {
        try tracker.addRules([
            RuleDraft(name: "weekday", conditions: [.dayOfWeek(.weekday)], actions: RuleActions(addTags: ["weekday"])),
            RuleDraft(name: "weekend", conditions: [.dayOfWeek(.weekend)], actions: RuleActions(addTags: ["weekend"])),
        ])

        try tracker.importStatement(Build.statement([
            Build.purchase("2026-02-06", "ZORBA FRIDAY", 1000),
            Build.purchase("2026-02-07", "ZORBA SATURDAY", 1000),
            Build.purchase("2026-02-08", "ZORBA SUNDAY", 1000),
            Build.purchase("2026-02-09", "ZORBA MONDAY", 1000),
        ]), from: Build.file())

        #expect(try tracker.transaction("ZORBA FRIDAY").tags == ["weekday"])
        #expect(try tracker.transaction("ZORBA SATURDAY").tags == ["weekend"])
        #expect(try tracker.transaction("ZORBA SUNDAY").tags == ["weekend"])
        #expect(try tracker.transaction("ZORBA MONDAY").tags == ["weekday"])
    }

    @Test func accountConditionsMatchOneAccount() throws {
        let visa = try #require(try tracker.importStatement(Build.statement(for: Build.visa, [
            Build.purchase("2026-02-02", "ZORBA ON VISA", 1000),
        ]), from: Build.file("visa.pdf")).added)
        try tracker.importStatement(Build.statement([
            Build.purchase("2026-02-02", "ZORBA ON CHEQUING", 1000),
        ]), from: Build.file("chequing.pdf"))

        try tracker.addRule(RuleDraft(name: "Visa", conditions: [.account(isAnyOf: [visa.account.id])],
                                      actions: RuleActions(addTags: ["visa"])))

        #expect(try tracker.transaction("ZORBA ON VISA").tags == ["visa"])
        #expect(try tracker.transaction("ZORBA ON CHEQUING").tags.isEmpty)
    }

    @Test func kindConditionsMatchTheKindTheStatementGave() throws {
        try tracker.addRule(RuleDraft(name: "Refunds", conditions: [.kind(isAnyOf: [.refund])],
                                      actions: RuleActions(addTags: ["refund"])))

        try tracker.importStatement(Build.statement(for: Build.visa, [
            Build.purchase("2026-02-02", "ZORBA BOUGHT", 1000),
            Build.refund("2026-02-03", "ZORBA RETURNED", 1000),
        ]), from: Build.file())

        #expect(try tracker.transaction("ZORBA BOUGHT").tags.isEmpty)
        #expect(try tracker.transaction("ZORBA RETURNED").tags == ["refund"])
    }

    @Test func allConditionsOrAnyCondition() throws {
        let conditions: [RuleCondition] = [.rawDescription(.contains(["ZORBA"])), .amount(.over(5000))]
        try tracker.addRules([
            RuleDraft(name: "all", match: .all, conditions: conditions, actions: RuleActions(addTags: ["all"])),
            RuleDraft(name: "any", match: .any, conditions: conditions, actions: RuleActions(addTags: ["any"])),
        ])

        try tracker.importStatement(Build.statement([
            Build.purchase("2026-02-02", "ZORBA SMALL", 1000),
            Build.purchase("2026-02-03", "ZORBA BIG", 9000),
            Build.purchase("2026-02-04", "MEZES BIG", 9000),
            Build.purchase("2026-02-05", "MEZES SMALL", 1000),
        ]), from: Build.file())

        #expect(try tracker.transaction("ZORBA SMALL").tags == ["any"])
        #expect(try tracker.transaction("ZORBA BIG").tags == ["all", "any"])
        #expect(try tracker.transaction("MEZES BIG").tags == ["any"])
        #expect(try tracker.transaction("MEZES SMALL").tags.isEmpty)
    }

    @Test func aRuleWithNoConditionsMatchesNothing() throws {
        try tracker.addRule(RuleDraft(name: "empty", conditions: [], actions: RuleActions(categoryID: dining)))

        try tracker.importPurchases(["ZORBA TAVERNA"])

        #expect(try tracker.transaction("ZORBA TAVERNA").category.id == Category.uncategorizedID)
    }

    @Test func anInvalidPatternMatchesNothing() throws {
        try tracker.addRule(RuleDraft(name: "broken", conditions: [.rawDescription(.matchesPattern("(unclosed"))],
                                      actions: RuleActions(categoryID: dining)))

        try tracker.importPurchases(["(unclosed"])

        #expect(try tracker.transaction("(unclosed").category.id == Category.uncategorizedID)
    }
}
