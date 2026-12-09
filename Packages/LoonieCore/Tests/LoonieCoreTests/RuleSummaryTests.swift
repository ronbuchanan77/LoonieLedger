import Testing
import LoonieCore

/// Each Rule described in plain words, for the Rules list and the editor.
@Suite("Rule summaries")
struct RuleSummaryTests {
    let tracker: LoonieTracker

    init() throws {
        tracker = try LoonieTracker.inMemory()
    }

    private func summary(_ conditions: [RuleCondition], _ actions: RuleActions = RuleActions(), match: RuleMatch = .all,
                         stop: Bool = false) throws -> RuleSummary {
        try tracker.ruleSummary(of: RuleDraft(name: "x", match: match, conditions: conditions, actions: actions,
                                              stopsProcessing: stop))
    }

    @Test func textConditions() throws {
        #expect(try summary([.merchantName(.isAnyOf(["Zorba"]))]).conditions == "If the merchant is “Zorba”")
        #expect(try summary([.merchantName(.isAnyOf(["Zorba", "Mezes"]))]).conditions
            == "If the merchant is “Zorba” or “Mezes”")
        #expect(try summary([.merchantName(.startsWith(["A", "B", "C"]))]).conditions
            == "If the merchant starts with “A”, “B” or “C”")
        #expect(try summary([.rawDescription(.contains(["A", "B", "C", "D", "E"]))]).conditions
            == "If the bank description contains “A”, “B”, “C” or 2 more")
        #expect(try summary([.rawDescription(.matchesPattern("^TAV [0-9]+"))]).conditions
            == "If the bank description matches the pattern “^TAV [0-9]+”")
    }

    @Test func amountConditions() throws {
        #expect(try summary([.amount(.exactly(1000))]).conditions == "If the amount is exactly $10.00")
        #expect(try summary([.amount(.over(123456))]).conditions == "If the amount is over $1,234.56")
        #expect(try summary([.amount(.under(5))]).conditions == "If the amount is under $0.05")
        #expect(try summary([.amount(.between(1000, 5000))]).conditions == "If the amount is between $10.00 and $50.00")
    }

    @Test func accountDayAndKindConditions() throws {
        let visa = try #require(try tracker.importStatement(Build.statement(for: Build.visa, [
            Build.purchase("2026-02-02", "ZORBA", 1000),
        ]), from: Build.file()).added).account

        #expect(try summary([.account(isAnyOf: [visa.id])]).conditions == "If the Account is \(Build.visa.name) ••1234")
        #expect(try summary([.dayOfWeek(.weekday)]).conditions == "If it is on a weekday")
        #expect(try summary([.dayOfWeek(.weekend)]).conditions == "If it is on a weekend")
        #expect(try summary([.kind(isAnyOf: [.cardPayment, .cashBack])]).conditions
            == "If it is a card payment or Cash Back")
    }

    @Test func allOrAny() throws {
        let conditions: [RuleCondition] = [.merchantName(.isAnyOf(["Zorba"])), .amount(.over(1000))]
        #expect(try summary(conditions, match: .all).conditions == "If the merchant is “Zorba” and the amount is over $10.00")
        #expect(try summary(conditions, match: .any).conditions == "If the merchant is “Zorba” or the amount is over $10.00")
        #expect(try summary([]).conditions == "No conditions, so it matches nothing")
    }

    @Test func actions() throws {
        #expect(try summary([], RuleActions(categoryID: "dining", addTags: ["greek", "date-night"],
                                            renameMerchantTo: "Zorba", exclude: .workExpense), stop: true).actions
            == "Set the Category to Dining, add #greek #date-night, show the merchant as “Zorba”, Exclude it as Work expense, then stop")
        #expect(try summary([], RuleActions(addTags: ["greek"])).actions == "Add #greek")
        #expect(try summary([], RuleActions()).actions == "Does nothing")
        #expect(try summary([], RuleActions(), stop: true).actions == "Stop")
    }
}
