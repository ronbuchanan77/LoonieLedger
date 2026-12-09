import Testing
import LoonieCore

/// Changing Rules after they are saved: update, reorder, on/off, delete and
/// adding back Starter Rules. Every change sorts the stored transactions again.
/// The test merchants are made up so no Starter Rule matches them.
@Suite("Rule editing")
struct RuleEditingTests {
    let tracker: LoonieTracker
    let dining: String
    let shopping: String

    init() throws {
        tracker = try LoonieTracker.inMemory()
        dining = try tracker.categoryID(named: "Dining")
        shopping = try tracker.categoryID(named: "Shopping")
    }

    // MARK: Update

    @Test func updatingARuleChangesItInPlaceAndSortsAgain() throws {
        let rules = try tracker.addRules([
            .description(contains: "MEZES", RuleActions(categoryID: dining)),
            .description(contains: "ZORBA", name: "Zorba", RuleActions(categoryID: dining)),
        ])
        try tracker.importPurchases(["ZORBA TAVERNA"])

        let updated = try tracker.updateRule(id: rules[1].id, with: RuleDraft(
            name: "Zorba is shopping", conditions: [.rawDescription(.contains(["ZORBA"]))],
            actions: RuleActions(categoryID: shopping, addTags: ["greek"])
        ))

        #expect(updated.id == rules[1].id)
        #expect(updated.name == "Zorba is shopping")
        #expect(Array(try tracker.rules().map(\.id).prefix(2)) == rules.map(\.id), "It keeps its place")
        let listed = try tracker.transaction("ZORBA TAVERNA")
        #expect(listed.category.id == shopping)
        #expect(listed.tags == ["greek"])
        #expect(listed.categorySource == .rule(RuleReference(id: updated.id, name: "Zorba is shopping")))
    }

    @Test func anEditedStarterRuleStaysAStarterRule() throws {
        let starter = try #require(try tracker.rules().first { $0.starterKey == "dining" })
        var draft = RuleDraft(starter)
        draft.name = "My dining"

        let updated = try tracker.updateRule(id: starter.id, with: draft)

        #expect(updated.isStarter)
        #expect(updated.starterKey == "dining")
        #expect(try tracker.rules().first { $0.id == starter.id } == updated)
    }

    @Test func aDraftMadeFromARuleSavesBackUnchanged() throws {
        let rule = try tracker.addRule(RuleDraft(
            name: "Everything", match: .any,
            conditions: [.merchantName(.startsWith(["Zorba"])), .amount(.between(100, 200)), .dayOfWeek(.weekend)],
            actions: RuleActions(categoryID: dining, addTags: ["x"], renameMerchantTo: "Z", exclude: .notMine),
            stopsProcessing: true, isEnabled: false
        ))

        #expect(try tracker.updateRule(id: rule.id, with: RuleDraft(rule)) == rule)
    }

    @Test func updatingARuleThatIsGoneFails() throws {
        #expect(throws: RuleError.noSuchRule("nope")) {
            try tracker.updateRule(id: "nope", with: .description(contains: "ZORBA", RuleActions(categoryID: dining)))
        }
    }

    // MARK: Future Statements only

    /// Imports one purchase in its own Statement, after everything imported so far.
    private func importLater(_ description: String, month: Int) throws {
        let mm = String(format: "%02d", month)
        try tracker.importStatement(Build.statement(from: "2026-\(mm)-01", to: "2026-\(mm)-28", [
            Build.purchase("2026-\(mm)-02", description, 2500),
        ]), from: Build.file("\(description).pdf"))
    }

    @Test func savingAnEditAsFutureStatementsOnlyLeavesHistoryAsItWas() throws {
        let rule = try tracker.addRule(.description(contains: "ZORBA", RuleActions(categoryID: dining, addTags: ["greek"])))
        try tracker.importPurchases(["ZORBA TAVERNA"], file: "feb.pdf")

        var draft = RuleDraft(rule)
        draft.actions = RuleActions(categoryID: shopping)
        draft.appliesTo = .futureStatementsOnly
        let updated = try tracker.updateRule(id: rule.id, with: draft)
        try importLater("ZORBA GRILL", month: 3)

        #expect(updated.appliesTo == .futureStatementsOnly)
        let old = try tracker.transaction("ZORBA TAVERNA")
        #expect(old.category.id == dining, "Already imported: sorted as before the edit")
        #expect(old.tags == ["greek"])
        #expect(old.categorySource == .rule(updated.reference))
        let new = try tracker.transaction("ZORBA GRILL")
        #expect(new.category.id == shopping)
        #expect(new.tags.isEmpty)
    }

    @Test func editingAFutureOnlyRuleLeavesWhatItAlreadySortedAlone() throws {
        try tracker.importPurchases(["ZORBA OLD"], file: "jan.pdf")
        var draft = RuleDraft.description(contains: "ZORBA", RuleActions(categoryID: dining))
        draft.appliesTo = .futureStatementsOnly
        let rule = try tracker.addRule(draft)
        try importLater("ZORBA NEW", month: 3)

        draft.actions = RuleActions(categoryID: shopping)
        try tracker.updateRule(id: rule.id, with: draft)
        try importLater("ZORBA LATER", month: 4)

        #expect(try tracker.transaction("ZORBA OLD").category.id == Category.uncategorizedID)
        #expect(try tracker.transaction("ZORBA NEW").category.id == dining)
        #expect(try tracker.transaction("ZORBA LATER").category.id == shopping)
    }

    @Test func historyStaysAsItWasWhenTheRulesRunAgain() throws {
        let rule = try tracker.addRule(.description(contains: "ZORBA", RuleActions(categoryID: dining)))
        try tracker.importPurchases(["ZORBA TAVERNA"], file: "feb.pdf")
        var draft = RuleDraft(rule)
        draft.actions = RuleActions(categoryID: shopping)
        draft.appliesTo = .futureStatementsOnly
        try tracker.updateRule(id: rule.id, with: draft)

        try tracker.addRule(.description(contains: "NOTHING HERE", RuleActions(categoryID: shopping)))
        draft.name = "Renamed"
        try tracker.updateRule(id: rule.id, with: draft)

        #expect(try tracker.transaction("ZORBA TAVERNA").category.id == dining)
    }

    @Test func switchingOffAFutureOnlyRuleTakesItOffHistoryToo() throws {
        let rule = try tracker.addRule(.description(contains: "ZORBA", RuleActions(categoryID: dining)))
        try tracker.importPurchases(["ZORBA TAVERNA"], file: "feb.pdf")
        var draft = RuleDraft(rule)
        draft.appliesTo = .futureStatementsOnly
        try tracker.updateRule(id: rule.id, with: draft)

        draft.isEnabled = false
        try tracker.updateRule(id: rule.id, with: draft)

        #expect(try tracker.transaction("ZORBA TAVERNA").category.id == Category.uncategorizedID)
    }

    @Test func switchingAnEditedRuleBackToAllStatementsSortsHistoryTheNewWay() throws {
        let rule = try tracker.addRule(.description(contains: "ZORBA", RuleActions(categoryID: dining)))
        try tracker.importPurchases(["ZORBA TAVERNA"], file: "feb.pdf")
        var draft = RuleDraft(rule)
        draft.actions = RuleActions(categoryID: shopping)
        draft.appliesTo = .futureStatementsOnly
        try tracker.updateRule(id: rule.id, with: draft)

        draft.appliesTo = .allStatements
        try tracker.updateRule(id: rule.id, with: draft)

        #expect(try tracker.transaction("ZORBA TAVERNA").category.id == shopping)
    }

    @Test func switchingAFutureOnlyRuleToAllStatementsSortsHistory() throws {
        try tracker.importPurchases(["ZORBA TAVERNA"])
        var draft = RuleDraft.description(contains: "ZORBA", RuleActions(categoryID: dining))
        draft.appliesTo = .futureStatementsOnly
        let rule = try tracker.addRule(draft)
        #expect(try tracker.transaction("ZORBA TAVERNA").category.id == Category.uncategorizedID)

        draft.appliesTo = .allStatements
        try tracker.updateRule(id: rule.id, with: draft)

        #expect(try tracker.transaction("ZORBA TAVERNA").category.id == dining)
    }

    // MARK: Reorder

    @Test func movingARuleChangesWhichCategoryWins() throws {
        let rules = try tracker.addRules([
            .description(contains: "ZORBA", RuleActions(categoryID: dining)),
            .description(contains: "ZORBA", RuleActions(categoryID: shopping)),
        ])
        try tracker.importPurchases(["ZORBA TAVERNA"])
        #expect(try tracker.transaction("ZORBA TAVERNA").category.id == dining)

        try tracker.moveRule(id: rules[1].id, to: 0)

        #expect(Array(try tracker.rules().map(\.id).prefix(2)) == [rules[1].id, rules[0].id])
        #expect(try tracker.transaction("ZORBA TAVERNA").category.id == shopping)
    }

    @Test func aRuleCanBeMovedToTheBottom() throws {
        let rule = try tracker.addRule(.description(contains: "ZORBA", RuleActions(categoryID: dining)))

        try tracker.moveRule(id: rule.id, to: Int.max)

        #expect(try tracker.rules().last?.id == rule.id)
    }

    @Test func rulesCanBePutInAnyOrder() throws {
        let ids = try tracker.rules().map(\.id)
        let reversed = Array(ids.reversed())

        try tracker.reorderRules(reversed)

        #expect(try tracker.rules().map(\.id) == reversed)
    }

    @Test func reorderingNeedsEveryRuleOnce() throws {
        let ids = try tracker.rules().map(\.id)

        #expect(throws: RuleError.notEveryRule) { try tracker.reorderRules(Array(ids.dropFirst())) }
        #expect(throws: RuleError.notEveryRule) { try tracker.reorderRules(ids + [ids[0]]) }
        #expect(try tracker.rules().map(\.id) == ids)
    }

    @Test func newRulesStillGoToTheTopAfterReordering() throws {
        try tracker.reorderRules(try tracker.rules().map(\.id).reversed())

        let rule = try tracker.addRule(.description(contains: "ZORBA", RuleActions(categoryID: dining)))

        #expect(try tracker.rules().first?.id == rule.id)
    }

    // MARK: On and off

    @Test func switchingARuleOffAndOnAgain() throws {
        let rule = try tracker.addRule(.description(contains: "ZORBA", RuleActions(categoryID: dining, addTags: ["greek"])))
        try tracker.importPurchases(["ZORBA TAVERNA"])

        try tracker.setRuleEnabled(id: rule.id, false)
        #expect(try tracker.rules().first { $0.id == rule.id }?.isEnabled == false)
        #expect(try tracker.transaction("ZORBA TAVERNA").category.id == Category.uncategorizedID)
        #expect(try tracker.transaction("ZORBA TAVERNA").tags.isEmpty)

        try tracker.setRuleEnabled(id: rule.id, true)
        #expect(try tracker.transaction("ZORBA TAVERNA").category.id == dining)
        #expect(try tracker.transaction("ZORBA TAVERNA").tags == ["greek"])
    }

    @Test func switchingOffARuleThatIsGoneFails() throws {
        #expect(throws: RuleError.noSuchRule("nope")) { try tracker.setRuleEnabled(id: "nope", false) }
    }

    // MARK: Delete and add back Starter Rules

    @Test func noStarterRulesAreMissingAtFirst() throws {
        #expect(try tracker.deletedStarterRuleCount() == 0)
        #expect(try tracker.addBackStarterRules().isEmpty)
    }

    @Test func addingBackStarterRulesRestoresOnlyTheDeletedOnes() throws {
        let rules = try tracker.rules()
        let cardPayments = try #require(rules.first { $0.starterKey == "card-payments" })
        let cashBack = try #require(rules.first { $0.starterKey == "cash-back" })
        let dining = try #require(rules.first { $0.starterKey == "dining" })
        var edited = RuleDraft(dining)
        edited.name = "Restaurants"
        edited.conditions = [.merchantName(.isAnyOf(["Zorba"]))]
        try tracker.updateRule(id: dining.id, with: edited)
        try tracker.deleteRule(id: cardPayments.id)
        try tracker.deleteRule(id: cashBack.id)
        try tracker.importStatement(Build.statement(for: Build.visa, [
            Build.cardPayment("2026-02-10", "PAYMENT FROM - *****21*2345", 150000),
        ]), from: Build.file("visa.pdf"))
        #expect(try tracker.deletedStarterRuleCount() == 2)
        #expect(try tracker.transaction("PAYMENT FROM - *****21*2345").category.id == Category.uncategorizedID)

        let added = try tracker.addBackStarterRules()

        #expect(added.map(\.starterKey) == ["card-payments", "cash-back"])
        #expect(added.map(\.name) == [cardPayments.name, cashBack.name])
        #expect(added.allSatisfy { $0.isStarter && $0.isEnabled && $0.appliesTo == .allStatements })
        let after = try tracker.rules()
        #expect(after.suffix(2).map(\.starterKey) == ["card-payments", "cash-back"], "Added back at the bottom")
        #expect(after.count == rules.count)
        let stillEdited = try #require(after.first { $0.starterKey == "dining" })
        #expect(stillEdited.name == "Restaurants")
        #expect(stillEdited.conditions == [.merchantName(.isAnyOf(["Zorba"]))])
        #expect(try tracker.deletedStarterRuleCount() == 0)
        #expect(try tracker.transaction("PAYMENT FROM - *****21*2345").category.id == Category.transferID)
    }

    // MARK: The list

    @Test func theListShowsEachRuleWithItsMatchCount() throws {
        let rules = try tracker.addRules([
            .description(contains: "ZORBA", name: "Zorba", RuleActions(categoryID: dining)),
            .description(contains: "TAVERNA", name: "Taverna", RuleActions(addTags: ["greek"])),
            .description(contains: "NOWHERE", name: "Nowhere", RuleActions(addTags: ["never"])),
        ])
        try tracker.importPurchases(["ZORBA TAVERNA", "ZORBA GRILL", "MEZES TAVERNA", "TIM HORTONS #2214"])

        let list = try tracker.ruleList()

        #expect(list.map(\.rule) == (try tracker.rules()))
        #expect(list.prefix(3).map(\.matchCount) == [2, 2, 0])
        #expect(list.prefix(3).map(\.id) == rules.map(\.id))
        #expect(list.first { $0.rule.starterKey == "dining" }?.matchCount == 1)
        #expect(list[0].summary == RuleSummary(
            conditions: "If the bank description contains “ZORBA”",
            actions: "Set the Category to Dining"
        ))
    }

    @Test func aRuleThatIsOffCountsNoMatches() throws {
        try tracker.addRule(.description(contains: "ZORBA", RuleActions(categoryID: dining), enabled: false))
        try tracker.importPurchases(["ZORBA TAVERNA"])

        #expect(try tracker.ruleList()[0].matchCount == 0)
    }
}
