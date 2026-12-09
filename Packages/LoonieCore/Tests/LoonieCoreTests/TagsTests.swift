import Testing
import LoonieCore
import StatementReader

/// Tags: added and removed by hand on top of what the Rules add, renamed or
/// removed everywhere, added to a selection, searched for, and Spend by Tag.
/// The test merchants are made up so no Starter Rule matches them.
@Suite("Tags")
struct TagsTests {
    let tracker: LoonieTracker

    init() throws {
        tracker = try LoonieTracker.inMemory()
    }

    private func tags(_ rawDescription: String) throws -> [String] {
        try tracker.transaction(rawDescription).tags
    }

    /// The Tags summary, leaving out Tags no transaction carries (such as
    /// those only Starter Rules add).
    private func usedTags(in period: SpendPeriod? = nil) throws -> [TagSummary] {
        try tracker.tagSummaries(in: period).filter { $0.transactionCount > 0 }
    }

    // MARK: Adding and removing by hand

    @Test func aTagAddedByHandIsListedCleaned() throws {
        try tracker.importPurchases(["ZORBA TAVERNA"])

        try tracker.addTag("#Vacation 2026", toTransaction: try tracker.transaction("ZORBA TAVERNA").id)

        #expect(try tags("ZORBA TAVERNA") == ["vacation-2026"])
    }

    @Test func tagsAreListedAlphabetically() throws {
        try tracker.importPurchases(["ZORBA TAVERNA"])
        let id = try tracker.transaction("ZORBA TAVERNA").id

        try tracker.addTag("work", toTransaction: id)
        try tracker.addTag("athens", toTransaction: id)

        #expect(try tags("ZORBA TAVERNA") == ["athens", "work"])
    }

    @Test func addingATagTwiceKeepsOne() throws {
        try tracker.importPurchases(["ZORBA TAVERNA"])
        let id = try tracker.transaction("ZORBA TAVERNA").id

        try tracker.addTag("athens", toTransaction: id)
        try tracker.addTag("#Athens", toTransaction: id)

        #expect(try tags("ZORBA TAVERNA") == ["athens"])
    }

    @Test func aBlankTagCannotBeAdded() throws {
        try tracker.importPurchases(["ZORBA TAVERNA"])
        let id = try tracker.transaction("ZORBA TAVERNA").id

        #expect(throws: TagError.blankName) { try tracker.addTag(" # ", toTransaction: id) }
        #expect(try tags("ZORBA TAVERNA") == [])
    }

    @Test func addingATagToAnUnknownTransactionFails() throws {
        #expect(throws: HandEditError.unknownTransaction("nope")) {
            try tracker.addTag("athens", toTransaction: "nope")
        }
    }

    @Test func aTagAddedByHandCanBeRemoved() throws {
        try tracker.importPurchases(["ZORBA TAVERNA"])
        let id = try tracker.transaction("ZORBA TAVERNA").id
        try tracker.addTag("athens", toTransaction: id)

        try tracker.removeTag("athens", fromTransaction: id)

        #expect(try tags("ZORBA TAVERNA") == [])
    }

    @Test func addingATagLeavesOtherTransactionsAlone() throws {
        try tracker.importPurchases(["ZORBA TAVERNA", "ZORBA GRILL"])

        try tracker.addTag("athens", toTransaction: try tracker.transaction("ZORBA TAVERNA").id)

        #expect(try tags("ZORBA GRILL") == [])
    }

    // MARK: Combining with the Rules

    @Test func ruleTagsAndHandTagsCombine() throws {
        try tracker.addRule(.description(contains: "ZORBA", RuleActions(addTags: ["greek"])))
        try tracker.importPurchases(["ZORBA TAVERNA"])

        try tracker.addTag("athens", toTransaction: try tracker.transaction("ZORBA TAVERNA").id)

        #expect(try tags("ZORBA TAVERNA") == ["athens", "greek"])
    }

    @Test func aRuleTagCanBeRemovedByHand() throws {
        try tracker.addRule(.description(contains: "ZORBA", RuleActions(addTags: ["greek", "dinner"])))
        try tracker.importPurchases(["ZORBA TAVERNA"])

        try tracker.removeTag("greek", fromTransaction: try tracker.transaction("ZORBA TAVERNA").id)

        #expect(try tags("ZORBA TAVERNA") == ["dinner"])
    }

    @Test func aTagRemovedByHandStaysOffWhenRulesReRun() throws {
        try tracker.addRule(.description(contains: "ZORBA", RuleActions(addTags: ["greek"])))
        try tracker.importPurchases(["ZORBA TAVERNA"])
        try tracker.removeTag("greek", fromTransaction: try tracker.transaction("ZORBA TAVERNA").id)

        try tracker.addRule(.description(contains: "TAVERNA", RuleActions(addTags: ["greek", "taverna"])))

        #expect(try tags("ZORBA TAVERNA") == ["taverna"])
    }

    @Test func aTagAddedByHandStaysWhenTheRuleThatAlsoAddedItIsDeleted() throws {
        let rule = try tracker.addRule(.description(contains: "ZORBA", RuleActions(addTags: ["greek"])))
        try tracker.importPurchases(["ZORBA TAVERNA"])
        try tracker.addTag("greek", toTransaction: try tracker.transaction("ZORBA TAVERNA").id)

        try tracker.deleteRule(id: rule.id)

        #expect(try tags("ZORBA TAVERNA") == ["greek"])
    }

    @Test func handTagsSurviveAnotherStatementBeingImported() throws {
        try tracker.importPurchases(["ZORBA TAVERNA"], file: "feb.pdf")
        try tracker.addTag("athens", toTransaction: try tracker.transaction("ZORBA TAVERNA").id)

        try tracker.importStatement(
            Build.statement(from: "2026-03-01", to: "2026-03-31", [Build.purchase("2026-03-02", "ZORBA GRILL", 900)]),
            from: Build.file("mar.pdf")
        )

        #expect(try tags("ZORBA TAVERNA") == ["athens"])
    }

    @Test func addingBackARemovedRuleTagShowsItAgain() throws {
        try tracker.addRule(.description(contains: "ZORBA", RuleActions(addTags: ["greek"])))
        try tracker.importPurchases(["ZORBA TAVERNA"])
        let id = try tracker.transaction("ZORBA TAVERNA").id
        try tracker.removeTag("greek", fromTransaction: id)

        try tracker.addTag("greek", toTransaction: id)

        #expect(try tags("ZORBA TAVERNA") == ["greek"])
    }

    // MARK: Bulk

    @Test func aTagCanBeAddedToSeveralTransactionsAtOnce() throws {
        try tracker.importPurchases(["ZORBA TAVERNA", "ZORBA GRILL", "PLAKA CAFE"])
        let ids = try ["ZORBA TAVERNA", "ZORBA GRILL"].map { try tracker.transaction($0).id }

        try tracker.addTag("athens", toTransactions: ids)

        #expect(try tags("ZORBA TAVERNA") == ["athens"])
        #expect(try tags("ZORBA GRILL") == ["athens"])
        #expect(try tags("PLAKA CAFE") == [])
    }

    @Test func bulkAddingWithAnUnknownTransactionChangesNothing() throws {
        try tracker.importPurchases(["ZORBA TAVERNA"])
        let id = try tracker.transaction("ZORBA TAVERNA").id

        #expect(throws: HandEditError.unknownTransaction("nope")) {
            try tracker.addTag("athens", toTransactions: [id, "nope"])
        }
        #expect(try tags("ZORBA TAVERNA") == [])
    }

    // MARK: Renaming

    @Test func renamingATagRenamesItOnEveryTransaction() throws {
        try tracker.importPurchases(["ZORBA TAVERNA", "ZORBA GRILL"])
        try tracker.addTag("athens", toTransactions: try ["ZORBA TAVERNA", "ZORBA GRILL"].map { try tracker.transaction($0).id })

        let newName = try tracker.renameTag("athens", to: "#Greece 2026")

        #expect(newName == "greece-2026")
        #expect(try tags("ZORBA TAVERNA") == ["greece-2026"])
        #expect(try tags("ZORBA GRILL") == ["greece-2026"])
        #expect(try usedTags().map(\.name) == ["greece-2026"])
    }

    @Test func renamingATagRenamesItInsideRules() throws {
        try tracker.addRule(.description(contains: "ZORBA", name: "Zorba", RuleActions(addTags: ["greek", "dinner"])))
        try tracker.importPurchases(["ZORBA TAVERNA"])

        try tracker.renameTag("greek", to: "hellenic")

        #expect(try tracker.rules().first { $0.name == "Zorba" }?.actions.addTags == ["hellenic", "dinner"])
        #expect(try tags("ZORBA TAVERNA") == ["dinner", "hellenic"])

        // Later imports get the new name from the Rule.
        try tracker.importStatement(
            Build.statement(from: "2026-03-01", to: "2026-03-31", [Build.purchase("2026-03-02", "ZORBA GRILL", 900)]),
            from: Build.file("mar.pdf")
        )
        #expect(try tags("ZORBA GRILL") == ["dinner", "hellenic"])
    }

    @Test func renamingKeepsATagRemovedByHandRemoved() throws {
        try tracker.addRule(.description(contains: "ZORBA", RuleActions(addTags: ["greek"])))
        try tracker.importPurchases(["ZORBA TAVERNA", "ZORBA GRILL"])
        try tracker.removeTag("greek", fromTransaction: try tracker.transaction("ZORBA TAVERNA").id)

        try tracker.renameTag("greek", to: "hellenic")

        #expect(try tags("ZORBA TAVERNA") == [])
        #expect(try tags("ZORBA GRILL") == ["hellenic"])
    }

    @Test func renamingOntoAnExistingTagMergesThem() throws {
        try tracker.importPurchases(["ZORBA TAVERNA", "ZORBA GRILL"])
        try tracker.addTag("athens", toTransaction: try tracker.transaction("ZORBA TAVERNA").id)
        let grill = try tracker.transaction("ZORBA GRILL").id
        try tracker.addTag("athens", toTransaction: grill)
        try tracker.addTag("greece", toTransaction: grill)

        try tracker.renameTag("athens", to: "greece")

        #expect(try tags("ZORBA TAVERNA") == ["greece"])
        #expect(try tags("ZORBA GRILL") == ["greece"])
        #expect(try usedTags().map(\.name) == ["greece"])
    }

    @Test func renamingToABlankNameFails() throws {
        try tracker.importPurchases(["ZORBA TAVERNA"])
        try tracker.addTag("athens", toTransaction: try tracker.transaction("ZORBA TAVERNA").id)

        #expect(throws: TagError.blankName) { try tracker.renameTag("athens", to: "  ") }
        #expect(try tags("ZORBA TAVERNA") == ["athens"])
    }

    // MARK: Removing from all transactions

    @Test func deletingATagRemovesItFromEveryTransaction() throws {
        try tracker.importPurchases(["ZORBA TAVERNA", "ZORBA GRILL"])
        let ids = try ["ZORBA TAVERNA", "ZORBA GRILL"].map { try tracker.transaction($0).id }
        try tracker.addTag("athens", toTransactions: ids)
        try tracker.addTag("dinner", toTransaction: ids[0])

        try tracker.deleteTag("athens")

        #expect(try tags("ZORBA TAVERNA") == ["dinner"])
        #expect(try tags("ZORBA GRILL") == [])
        #expect(try usedTags().map(\.name) == ["dinner"])
    }

    @Test func deletingATagTakesItOutOfRulesSoReRunsDoNotBringItBack() throws {
        try tracker.addRule(.description(contains: "ZORBA", name: "Zorba", RuleActions(addTags: ["greek", "dinner"])))
        try tracker.importPurchases(["ZORBA TAVERNA"])

        try tracker.deleteTag("greek")
        try tracker.importStatement(
            Build.statement(from: "2026-03-01", to: "2026-03-31", [Build.purchase("2026-03-02", "ZORBA GRILL", 900)]),
            from: Build.file("mar.pdf")
        )

        #expect(try tracker.rules().first { $0.name == "Zorba" }?.actions.addTags == ["dinner"])
        #expect(try tags("ZORBA TAVERNA") == ["dinner"])
        #expect(try tags("ZORBA GRILL") == ["dinner"])
    }

    @Test func aDeletedTagCanBeAddedAgainLater() throws {
        try tracker.importPurchases(["ZORBA TAVERNA"])
        let id = try tracker.transaction("ZORBA TAVERNA").id
        try tracker.addTag("athens", toTransaction: id)
        try tracker.removeTag("athens", fromTransaction: id)
        try tracker.deleteTag("athens")

        try tracker.addTag("athens", toTransaction: id)

        #expect(try tags("ZORBA TAVERNA") == ["athens"])
    }

    // MARK: Search and filter

    @Test func searchFindsHashTags() throws {
        try tracker.importPurchases(["ZORBA TAVERNA", "ZORBA GRILL"])
        try tracker.addTag("vacation-2026", toTransaction: try tracker.transaction("ZORBA TAVERNA").id)

        let found = try tracker.transactions(matching: TransactionFilter(search: "#vacation"))

        #expect(found.map(\.rawDescription) == ["ZORBA TAVERNA"])
    }

    @Test func searchFindsTagsWithoutTheHash() throws {
        try tracker.importPurchases(["ZORBA TAVERNA", "ZORBA GRILL"])
        try tracker.addTag("vacation-2026", toTransaction: try tracker.transaction("ZORBA TAVERNA").id)

        #expect(try tracker.transactions(matching: TransactionFilter(search: "Vacation-2026")).map(\.rawDescription)
                == ["ZORBA TAVERNA"])
    }

    @Test func theTagFilterListsOnlyThatTagsTransactions() throws {
        try tracker.importPurchases(["ZORBA TAVERNA", "ZORBA GRILL", "PLAKA CAFE"])
        try tracker.addTag("athens", toTransactions: try ["ZORBA TAVERNA", "PLAKA CAFE"].map { try tracker.transaction($0).id })
        try tracker.addTag("athens-trip", toTransaction: try tracker.transaction("ZORBA GRILL").id)

        let found = try tracker.transactions(matching: TransactionFilter(tag: "#Athens"))

        #expect(Set(found.map(\.rawDescription)) == ["ZORBA TAVERNA", "PLAKA CAFE"])
    }

    // MARK: Tags summary: Spend by Tag

    @Test func theSummaryHasOneEntryPerTagWithItsSpendAndCountLargestFirst() throws {
        try tracker.importStatement(Build.statement([
            Build.purchase("2026-02-03", "ZORBA TAVERNA", 4_000),
            Build.purchase("2026-02-04", "ZORBA GRILL", 2_500),
            Build.purchase("2026-02-05", "PLAKA CAFE", 1_000),
        ]), from: Build.file())
        try tracker.addTag("athens", toTransactions: try ["ZORBA TAVERNA", "ZORBA GRILL"].map { try tracker.transaction($0).id })
        try tracker.addTag("coffee", toTransactions: try ["PLAKA CAFE", "ZORBA GRILL"].map { try tracker.transaction($0).id })

        let summary = try usedTags()

        #expect(summary.map(\.name) == ["athens", "coffee"])
        #expect(summary.map(\.spendCents) == [6_500, 3_500])
        #expect(summary.map(\.transactionCount) == [2, 2])
    }

    @Test func spendByTagCutsAcrossCategoriesAndTakesOffRefunds() throws {
        let dining = try tracker.categoryID(named: "Dining")
        let travel = try tracker.categoryID(named: "Travel")
        try tracker.addRules([
            .description(contains: "ZORBA", RuleActions(categoryID: dining, addTags: ["trip"])),
            .description(contains: "AEGEAN", RuleActions(categoryID: travel, addTags: ["trip"])),
        ])
        try tracker.importStatement(Build.statement(for: Build.visa, [
            Build.purchase("2026-02-03", "ZORBA TAVERNA", 4_000),
            Build.purchase("2026-02-04", "AEGEAN AIRLINES", 50_000),
            Build.refund("2026-02-09", "AEGEAN AIRLINES", 10_000),
        ]), from: Build.file())

        let trip = try #require(try tracker.tagSummaries().first { $0.name == "trip" })

        #expect(trip.spendCents == 44_000)
        #expect(trip.transactionCount == 3)
    }

    @Test func spendByTagLeavesOutTransfers() throws {
        let transfer = try tracker.categoryID(named: "Transfer")
        try tracker.importPurchases(["ZORBA TAVERNA", "MOVE TO SAVINGS"])
        let ids = try ["ZORBA TAVERNA", "MOVE TO SAVINGS"].map { try tracker.transaction($0).id }
        try tracker.setCategory(transfer, forTransaction: ids[1])

        try tracker.addTag("household", toTransactions: ids)

        let household = try #require(try usedTags().first)
        let counted = try tracker.transaction("ZORBA TAVERNA").amountCents
        #expect(household.spendCents == counted)
        #expect(household.transactionCount == 2)
    }

    @Test func spendByTagForAPeriodCountsOnlyTransactionsDatedInIt() throws {
        try tracker.importStatement(Build.statement(for: Build.visa, from: "2026-01-15", to: "2026-02-14", [
            Build.purchase("2026-01-20", "ZORBA TAVERNA", 3_000),
            Build.purchase("2026-02-03", "ZORBA GRILL", 6_000),
        ]), from: Build.file())
        try tracker.addTag("athens", toTransactions: try ["ZORBA TAVERNA", "ZORBA GRILL"].map { try tracker.transaction($0).id })

        let february = try usedTags(in: .month(StatementMonth(iso: "2026-02")!))

        #expect(february.map(\.name) == ["athens"])
        #expect(february.first?.spendCents == 6_000)
        #expect(february.first?.transactionCount == 1)
        #expect(try usedTags().first?.spendCents == 9_000)
    }

    @Test func tagsOnlyInRulesAreListedWithNoSpend() throws {
        try tracker.addRule(.description(contains: "NOTHING MATCHES THIS", RuleActions(addTags: ["someday"])))

        let someday = try #require(try tracker.tagSummaries().first { $0.name == "someday" })

        #expect(someday.spendCents == 0)
        #expect(someday.transactionCount == 0)
    }

    @Test func aTagNoLongerUsedAnywhereLeavesTheSummary() throws {
        try tracker.importPurchases(["ZORBA TAVERNA"])
        let id = try tracker.transaction("ZORBA TAVERNA").id
        try tracker.addTag("athens", toTransaction: id)

        try tracker.removeTag("athens", fromTransaction: id)

        #expect(try tracker.tagSummaries().contains { $0.name == "athens" } == false)
    }
}
