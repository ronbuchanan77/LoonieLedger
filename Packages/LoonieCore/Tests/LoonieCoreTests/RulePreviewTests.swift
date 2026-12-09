import Testing
import LoonieCore

/// The dry-run preview of a draft Rule: what it matches, what would change
/// (before → after), and whether a Rule higher up already wins. Saving the
/// previewed draft must give exactly what the preview showed.
/// The test merchants are made up so no Starter Rule matches them.
@Suite("Rule preview")
struct RulePreviewTests {
    let tracker: LoonieTracker
    let dining: String
    let shopping: String
    let visaID: String

    init() throws {
        tracker = try LoonieTracker.inMemory()
        dining = try tracker.categoryID(named: "Dining")
        shopping = try tracker.categoryID(named: "Shopping")
        visaID = try #require(try tracker.importStatement(Build.statement(for: Build.visa, [
            Build.purchase("2026-02-06", "ZORBA TAVERNA #12", 4500),   // Friday
            Build.purchase("2026-02-07", "ZORBA GRILL", 1200),         // Saturday
            Build.refund("2026-02-09", "ZORBA GRILL", 1200),           // Monday
            Build.purchase("2026-02-10", "MEZES #7", 8000),            // Tuesday
            Build.cardPayment("2026-02-12", "PAYMENT FROM - *****21*2345", 50000),
        ]), from: Build.file("visa.pdf")).added).account.id
        try tracker.importStatement(Build.statement([
            Build.purchase("2026-02-08", "ZORBA TAVERNA #3", 3000),    // Sunday
            Build.purchase("2026-02-11", "THE ZORBA", 999),
        ]), from: Build.file("chequing.pdf"))
    }

    // MARK: What it shows

    @Test func aNewRuleShowsItsMatchesAndWhatWouldChange() throws {
        let preview = try tracker.previewRule(.description(contains: "ZORBA TAVERNA", RuleActions(categoryID: dining)))

        #expect(preview.matchCount == 2)
        #expect(preview.changeCount == 2)
        #expect(preview.changes.map(\.rawDescription) == ["ZORBA TAVERNA #3", "ZORBA TAVERNA #12"], "Newest first")
        let change = try #require(preview.changes.first)
        #expect(change.before.category.id == Category.uncategorizedID)
        #expect(change.after.category.id == dining)
        #expect(change.amountCents == 3000)
        #expect(change.date == Build.date("2026-02-08"))
        #expect(preview.higherRuleWinsCount == 0)
    }

    @Test func previewingChangesNothing() throws {
        let rules = try tracker.rules()
        let transactions = try tracker.transactions()

        _ = try tracker.previewRule(.description(contains: "ZORBA", RuleActions(categoryID: dining, exclude: .other)))
        _ = try tracker.previewRule(.description(contains: "ZORBA", RuleActions(categoryID: shopping)),
                                    replacing: rules[0].id)

        #expect(try tracker.rules() == rules)
        #expect(try tracker.transactions() == transactions)
    }

    @Test func theSampleIsShortButTheCountIsAll() throws {
        let preview = try tracker.previewRule(.description(contains: "ZORBA", RuleActions(addTags: ["greek"])),
                                              sampleSize: 2)

        #expect(preview.matchCount == 5)
        #expect(preview.changeCount == 5)
        #expect(preview.changes.count == 2)
    }

    @Test func aRuleThatChangesNothingShowsNoChanges() throws {
        try tracker.addRule(.description(contains: "MEZES", RuleActions(categoryID: dining)))

        let preview = try tracker.previewRule(.description(contains: "MEZES #", RuleActions(categoryID: dining)))

        #expect(preview.matchCount == 1)
        #expect(preview.changeCount == 0)
        #expect(preview.higherRuleWinsCount == 0, "A new Rule goes on top, so it wins")
    }

    @Test func aRuleThatIsOffMatchesButChangesNothing() throws {
        let preview = try tracker.previewRule(
            .description(contains: "ZORBA", RuleActions(categoryID: dining), enabled: false)
        )

        #expect(preview.matchCount == 5)
        #expect(preview.changeCount == 0)
    }

    @Test func aFutureOnlyRuleMatchesButChangesNothingAlreadyImported() throws {
        var draft = RuleDraft.description(contains: "ZORBA", RuleActions(categoryID: dining))
        draft.appliesTo = .futureStatementsOnly

        let preview = try tracker.previewRule(draft)

        #expect(preview.matchCount == 5)
        #expect(preview.changeCount == 0)
        #expect(preview.changes.isEmpty)
    }

    @Test func anEditSavedAsFutureOnlyChangesNothingAlreadyImported() throws {
        let rule = try tracker.addRule(.description(contains: "ZORBA", RuleActions(categoryID: dining)))
        var draft = RuleDraft(rule)
        draft.actions = RuleActions(categoryID: shopping, addTags: ["greek"])
        draft.appliesTo = .futureStatementsOnly

        let preview = try tracker.previewRule(draft, replacing: rule.id)

        #expect(preview.matchCount == 5)
        #expect(preview.changeCount == 0)
        try expectSaveMatchesPreview(draft, replacing: rule.id) { try tracker.updateRule(id: rule.id, with: draft) }
    }

    @Test func categoriesSetByHandKeepTheirChoice() throws {
        let id = try tracker.transaction("MEZES #7").id
        try tracker.setCategory(shopping, forTransactions: [id])

        let preview = try tracker.previewRule(.description(contains: "MEZES", RuleActions(categoryID: dining)))

        #expect(preview.matchCount == 1)
        #expect(preview.changeCount == 0)
        #expect(preview.setByHandCount == 1)
    }

    // MARK: A Rule higher up already wins

    @Test func warnsWhenARuleHigherUpSetsTheCategoryFirst() throws {
        let rules = try tracker.addRules([
            .description(contains: "TAVERNA", RuleActions(categoryID: shopping)),
            .description(contains: "ZORBA", RuleActions(addTags: ["greek"])),
        ])

        var draft = RuleDraft(rules[1])
        draft.actions = RuleActions(categoryID: dining)
        let preview = try tracker.previewRule(draft, replacing: rules[1].id)

        #expect(preview.matchCount == 5)
        #expect(preview.higherRuleWinsCount == 2, "The two tavernas get Shopping from the Rule above")
    }

    @Test func warnsWhenARuleHigherUpStops() throws {
        let rules = try tracker.addRules([
            .description(contains: "GRILL", RuleActions(addTags: ["grill"]), stop: true),
            .description(contains: "ZORBA", RuleActions(addTags: ["greek"])),
        ])

        var draft = RuleDraft(rules[1])
        draft.actions = RuleActions(addTags: ["greek", "food"])
        let preview = try tracker.previewRule(draft, replacing: rules[1].id)

        #expect(preview.higherRuleWinsCount == 2, "Both ZORBA GRILLs stop before reaching it")
    }

    @Test func noWarningForTagsWhenAHigherRuleOnlySetsTheCategory() throws {
        let rules = try tracker.addRules([
            .description(contains: "TAVERNA", RuleActions(categoryID: shopping)),
            .description(contains: "ZORBA", RuleActions(addTags: ["greek"])),
        ])

        let preview = try tracker.previewRule(RuleDraft(rules[1]), replacing: rules[1].id)

        #expect(preview.higherRuleWinsCount == 0, "Tags add up, so nothing above beats it")
    }

    @Test func noWarningForTheRuleThatIsOnTop() throws {
        let rules = try tracker.addRules([
            .description(contains: "ZORBA", RuleActions(categoryID: dining)),
            .description(contains: "TAVERNA", RuleActions(categoryID: shopping)),
        ])

        let preview = try tracker.previewRule(RuleDraft(rules[0]), replacing: rules[0].id)

        #expect(preview.higherRuleWinsCount == 0)
    }

    // MARK: Preview equals save

    static let drafts: [RuleDraft] = [
        RuleDraft(name: "is any of", conditions: [.merchantName(.isAnyOf(["Zorba Grill", "Mezes"]))],
                  actions: RuleActions(categoryID: "dining")),
        RuleDraft(name: "contains", conditions: [.rawDescription(.contains(["taverna"]))],
                  actions: RuleActions(addTags: ["greek", "#Date Night"])),
        RuleDraft(name: "starts with", conditions: [.merchantName(.startsWith(["the"]))],
                  actions: RuleActions(renameMerchantTo: "The Zorba Place")),
        RuleDraft(name: "pattern", conditions: [.rawDescription(.matchesPattern("#[0-9]+$"))],
                  actions: RuleActions(exclude: .workExpense)),
        RuleDraft(name: "exactly", conditions: [.amount(.exactly(1200))], actions: RuleActions(categoryID: "shopping")),
        RuleDraft(name: "over", conditions: [.amount(.over(4000))], actions: RuleActions(addTags: ["big"])),
        RuleDraft(name: "under", conditions: [.amount(.under(1000))], actions: RuleActions(exclude: .paidBack)),
        RuleDraft(name: "between", conditions: [.amount(.between(1000, 3000))],
                  actions: RuleActions(categoryID: "travel", addTags: ["mid"])),
        RuleDraft(name: "weekday", conditions: [.dayOfWeek(.weekday)], actions: RuleActions(addTags: ["weekday"])),
        RuleDraft(name: "weekend", conditions: [.dayOfWeek(.weekend)], actions: RuleActions(categoryID: "dining")),
        RuleDraft(name: "kind", conditions: [.kind(isAnyOf: [.refund])], actions: RuleActions(categoryID: "health")),
        RuleDraft(name: "stop", conditions: [.kind(isAnyOf: [.cardPayment, .purchase])],
                  actions: RuleActions(addTags: ["all"]), stopsProcessing: true),
        RuleDraft(name: "any", match: .any,
                  conditions: [.rawDescription(.contains(["MEZES"])), .amount(.under(1000))],
                  actions: RuleActions(categoryID: "dining", addTags: ["any"], renameMerchantTo: "Any", exclude: .other)),
        RuleDraft(name: "off", conditions: [.rawDescription(.contains(["ZORBA"]))],
                  actions: RuleActions(categoryID: "dining"), isEnabled: false),
        RuleDraft(name: "future", conditions: [.rawDescription(.contains(["ZORBA"]))],
                  actions: RuleActions(categoryID: "dining"), appliesTo: .futureStatementsOnly),
    ]

    @Test(arguments: drafts)
    func savingANewRuleGivesWhatThePreviewShowed(_ draft: RuleDraft) throws {
        try tracker.setCategory(shopping, forTransactions: [try tracker.transaction("MEZES #7").id])

        try expectSaveMatchesPreview(draft) { try tracker.addRule(draft) }
    }

    @Test(arguments: drafts)
    func savingAnEditedRuleGivesWhatThePreviewShowed(_ draft: RuleDraft) throws {
        let rules = try tracker.addRules([
            .description(contains: "TAVERNA", RuleActions(categoryID: "travel", addTags: ["above"])),
            .description(contains: "ZORBA", RuleActions(categoryID: "groceries", addTags: ["old"], exclude: .notMine)),
        ])

        try expectSaveMatchesPreview(draft, replacing: rules[1].id) {
            try tracker.updateRule(id: rules[1].id, with: draft)
        }
    }

    @Test func excludingAPurchaseShowsItsMatchedRefundExcludedToo() throws {
        let purchase = try tracker.transactions().first { $0.rawDescription == "ZORBA GRILL" && $0.kind == .purchase }
        let refund = try tracker.transactions().first { $0.rawDescription == "ZORBA GRILL" && $0.kind == .refund }
        let purchaseID = try #require(purchase?.id)
        let refundID = try #require(refund?.id)
        guard case .matched(let link) = try tracker.refundStatus(forTransaction: refundID) else {
            Issue.record("The Refund should be matched to its purchase")
            return
        }
        #expect(link.transactionID == purchaseID)
        let draft = RuleDraft(name: "Grill purchases",
                              conditions: [.rawDescription(.contains(["ZORBA GRILL"])), .kind(isAnyOf: [.purchase])],
                              actions: RuleActions(exclude: .workExpense))

        let preview = try tracker.previewRule(draft, sampleSize: .max)

        #expect(preview.matchCount == 1, "The draft itself matches only the purchase")
        #expect(Set(preview.changes.map(\.transactionID)) == [purchaseID, refundID])
        let refundChange = try #require(preview.changes.first { $0.transactionID == refundID })
        #expect(refundChange.before.exclusion == nil)
        #expect(refundChange.after.exclusion == .workExpense, "A matched Refund follows its purchase (#20)")
        try expectSaveMatchesPreview(draft) { try tracker.addRule(draft) }
    }

    @Test func savingAnAccountRuleGivesWhatThePreviewShowed() throws {
        let draft = RuleDraft(name: "Visa", conditions: [.account(isAnyOf: [visaID])],
                              actions: RuleActions(addTags: ["visa"]))

        try expectSaveMatchesPreview(draft) { try tracker.addRule(draft) }
    }

    /// Previews `draft`, runs `save`, and checks that exactly the previewed
    /// transactions changed, each to what the preview said.
    private func expectSaveMatchesPreview(_ draft: RuleDraft, replacing id: String? = nil,
                                          _ save: () throws -> Rule) throws {
        let before = Dictionary(uniqueKeysWithValues: try tracker.transactions().map { ($0.id, SortingResult($0)) })
        let preview = try tracker.previewRule(draft, replacing: id, sampleSize: .max)

        try save()

        let after = Dictionary(uniqueKeysWithValues: try tracker.transactions().map { ($0.id, SortingResult($0)) })
        let changed = Set(after.keys.filter { before[$0] != after[$0] })
        #expect(Set(preview.changes.map(\.transactionID)) == changed, "\(draft.name)")
        #expect(preview.changeCount == changed.count, "\(draft.name)")
        for change in preview.changes {
            #expect(change.before == before[change.transactionID], "\(draft.name): \(change.rawDescription)")
            #expect(change.after == after[change.transactionID], "\(draft.name): \(change.rawDescription)")
        }
    }
}

extension SortingResult {
    /// What the Transactions list shows for one transaction.
    init(_ item: TransactionListItem) {
        self.init(category: item.category, tags: item.tags, merchantName: item.merchantName,
                  exclusion: item.exclusion?.reason)
    }
}
