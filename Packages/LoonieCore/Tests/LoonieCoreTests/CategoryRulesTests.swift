import Testing
import LoonieCore

/// Moving a merchant to a Category teaches the Category's own Rule, rather
/// than making a Rule per merchant. Test merchants are made up so no Starter
/// Rule matches them unless the test says so.
@Suite("Teaching a Category's Rule")
struct CategoryRulesTests {
    let tracker: LoonieTracker
    let transit: String
    let shopping: String

    init() throws {
        tracker = try LoonieTracker.inMemory()
        transit = try tracker.categoryID(named: "Transit")
        shopping = try tracker.categoryID(named: "Shopping")
    }

    private func rule(_ reference: RuleReference) throws -> Rule {
        try #require(try tracker.rules().first { $0.id == reference.id })
    }

    @Test func aMerchantIsAddedToTheCategorysExistingRule() throws {
        try tracker.importPurchases(["ZORBA FUEL #12"])
        let ruleCount = try tracker.rules().count

        let change = try tracker.sendMerchants(["Zorba Fuel"], toCategory: transit)

        #expect(!change.isNewRule)
        #expect(change.rule.name == "Transit merchants")
        #expect(try tracker.rules().count == ruleCount)
        #expect(try rule(change.rule).conditions.contains(.merchantName(.isAnyOf(["Shell", "STM", "Mobil", "Zorba Fuel"]))))
        let moved = try tracker.transaction("ZORBA FUEL #12")
        #expect(moved.category.id == transit)
        #expect(moved.categorySource == .rule(change.rule))
    }

    @Test func aHandSetCategoryGoesBackToTheRule() throws {
        try tracker.importPurchases(["ZORBA FUEL #12"])
        let id = try tracker.transaction("ZORBA FUEL #12").id
        try tracker.setCategory(transit, forTransactions: [id])
        #expect(try tracker.transaction("ZORBA FUEL #12").categorySource == .setByHand)

        let change = try tracker.sendMerchants(["Zorba Fuel"], toCategory: transit)

        #expect(try tracker.transaction("ZORBA FUEL #12").categorySource == .rule(change.rule))
    }

    @Test func aCategoryWithoutARuleGetsOne() throws {
        try tracker.importPurchases(["ZORBA PETS #12"])
        let pets = try tracker.createCategory(named: "Pets")
        #expect(try tracker.merchantRule(forCategory: pets.id) == nil)

        let change = try tracker.sendMerchants(["Zorba Pets"], toCategory: pets.id)

        #expect(change.isNewRule)
        #expect(change.rule.name == "Pets merchants")
        #expect(try tracker.merchantRule(forCategory: pets.id) == change.rule)
        #expect(try tracker.transaction("ZORBA PETS #12").category.id == pets.id)

        try tracker.importPurchases(["ZORBA KITTENS #1", "ZORBA KITTENS #2"], file: "mar.pdf")
        try tracker.sendMerchants(["Zorba Kittens"], toCategory: pets.id)
        #expect(try rule(change.rule).conditions == [.merchantName(.isAnyOf(["Zorba Pets", "Zorba Kittens"]))])
    }

    @Test func aMerchantMovesOutOfTheRuleThatHadIt() throws {
        try tracker.importPurchases(["ZORBA FUEL #12"])
        try tracker.sendMerchants(["Zorba Fuel"], toCategory: transit)

        let change = try tracker.sendMerchants(["Zorba Fuel"], toCategory: shopping)

        let transitRule = try #require(try tracker.merchantRule(forCategory: transit))
        #expect(!(try rule(transitRule).conditions.contains(.merchantName(.isAnyOf(["Shell", "STM", "Mobil", "Zorba Fuel"])))))
        #expect(try tracker.transaction("ZORBA FUEL #12").categorySource == .rule(change.rule))
    }

    @Test func whenARuleHigherUpWinsAMerchantGetsItsOwnRuleAtTheTop() throws {
        // A Rule of the user's at the top sends every ZORBA to Shopping.
        try tracker.addRule(.description(contains: "ZORBA", RuleActions(categoryID: shopping)))
        try tracker.importPurchases(["ZORBA FUEL #12"])

        let change = try tracker.sendMerchants(["Zorba Fuel"], toCategory: transit)

        #expect(change.isNewRule)
        #expect(change.rule.name == "Zorba Fuel is Transit")
        #expect(try tracker.rules().first?.id == change.rule.id)
        #expect(try tracker.transaction("ZORBA FUEL #12").category.id == transit)
    }

    @Test func undoPutsTheRulesAndHandEditsBack() throws {
        try tracker.importPurchases(["ZORBA FUEL #12"])
        let id = try tracker.transaction("ZORBA FUEL #12").id
        try tracker.setCategory(transit, forTransactions: [id])
        let rulesBefore = try tracker.rules()

        let change = try tracker.sendMerchants(["Zorba Fuel"], toCategory: transit)
        try tracker.undo(change)

        #expect(try tracker.rules() == rulesBefore)
        let back = try tracker.transaction("ZORBA FUEL #12")
        #expect(back.category.id == transit)
        #expect(back.categorySource == .setByHand)
    }
}
