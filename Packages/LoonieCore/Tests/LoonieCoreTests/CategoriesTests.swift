import Testing
import LoonieCore

@Suite("Default Categories")
struct CategoriesTests {
    @Test func aNewTrackerHasTheDefaultCategories() throws {
        let tracker = try LoonieTracker.inMemory()

        #expect(try tracker.categories().map(\.name) == [
            "Housing", "Groceries", "Dining", "Utilities", "Transit", "Shopping",
            "Subscriptions", "Health", "Travel", "Uncategorized", "Transfer",
        ])
    }

    @Test func uncategorizedCannotBeDeletedAndEveryOtherCategoryCan() throws {
        let tracker = try LoonieTracker.inMemory()

        let undeletable = try tracker.categories().filter { !$0.isDeletable }
        #expect(undeletable.map(\.name) == ["Uncategorized"])
        #expect(undeletable.first?.id == Category.uncategorizedID)
    }

    @Test func onlyTransferIsLeftOutOfSpend() throws {
        let tracker = try LoonieTracker.inMemory()

        let transfers = try tracker.categories().filter(\.isTransfer)
        #expect(transfers.map(\.name) == ["Transfer"])
        #expect(transfers.first?.id == Category.transferID)
    }

    @Test func everyCategoryHasAColourAndAnIcon() throws {
        let tracker = try LoonieTracker.inMemory()

        for category in try tracker.categories() {
            #expect(category.colorHex.count == 7 && category.colorHex.hasPrefix("#"), "\(category.name)")
            #expect(!category.iconName.isEmpty, "\(category.name)")
        }
    }

    @Test func aTransactionNoRuleMatchesIsUncategorized() throws {
        let tracker = try LoonieTracker.inMemory()

        try tracker.importPurchases(["POS Purchase 4471"])

        let listed = try tracker.transaction("POS Purchase 4471")
        #expect(listed.category.id == Category.uncategorizedID)
        #expect(listed.category.name == "Uncategorized")
        #expect(listed.categorySource == .noRule)
        #expect(listed.matchedRules.isEmpty)
    }
}
