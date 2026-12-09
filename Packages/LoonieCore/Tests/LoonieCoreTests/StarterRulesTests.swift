import Foundation
import Testing
import LoonieCore

@Suite("Starter Rules")
struct StarterRulesTests {
    @Test func starterRulesAreAddedOnFirstLaunch() throws {
        let tracker = try LoonieTracker.inMemory()

        let rules = try tracker.rules()
        #expect(rules.count > 5)
        #expect(rules.allSatisfy { $0.isStarter })
        #expect(rules.allSatisfy { $0.isEnabled })
        let keys = rules.compactMap(\.starterKey)
        #expect(keys.count == rules.count)
        #expect(Set(keys).count == keys.count, "Starter keys are unique")
        #expect(Array(keys.prefix(2)) == ["card-payments", "cash-back"])
    }

    @Test func thereIsAStarterRuleForEveryDefaultSpendCategory() throws {
        let tracker = try LoonieTracker.inMemory()

        let targeted = Set(try tracker.rules().compactMap(\.actions.categoryID))
        let spendCategories = try tracker.categories().filter { !$0.isTransfer && $0.id != Category.uncategorizedID }
        for category in spendCategories {
            #expect(targeted.contains(category.id), "No Starter Rule for \(category.name)")
        }
    }

    @Test func cardPaymentsAreTransfersAndStopThePass() throws {
        let tracker = try LoonieTracker.inMemory()

        try tracker.importStatement(Build.statement(for: Build.visa, [
            Build.cardPayment("2026-02-10", "PAYMENT FROM - *****21*2345", 150000),
        ]), from: Build.file("visa.pdf"))
        try tracker.importStatement(Build.statement([
            Build.purchase("2026-02-10", "MB-CREDIT CARD/LOC PAY. 4417", 150000),
        ]), from: Build.file("chequing.pdf"))

        let starter = try #require(try tracker.rules().first { $0.starterKey == "card-payments" })
        #expect(starter.stopsProcessing)
        for raw in ["PAYMENT FROM - *****21*2345", "MB-CREDIT CARD/LOC PAY. 4417"] {
            let listed = try tracker.transaction(raw)
            #expect(listed.category.id == Category.transferID, "\(raw)")
            #expect(listed.categorySource == .rule(RuleReference(id: starter.id, name: starter.name)), "\(raw)")
            #expect(listed.matchedRules.map(\.id) == [starter.id], "\(raw)")
        }
    }

    @Test func cashBackIsRecognised() throws {
        let tracker = try LoonieTracker.inMemory()

        try tracker.importStatement(Build.statement(for: Build.visa, [
            Build.cashBack("2026-02-14", "CASH BACK REWARD", 2311),
        ]), from: Build.file())

        let listed = try tracker.transaction("CASH BACK REWARD")
        #expect(listed.category.id == Category.transferID)
        #expect(listed.tags == ["cash-back"])
        #expect(listed.categorySource == .rule(RuleReference(
            id: try #require(try tracker.rules().first { $0.starterKey == "cash-back" }?.id), name: "Cash Back"
        )))
    }

    @Test(arguments: [
        ("LOBLAWS #1032 TORONTO ON", "Groceries"),
        ("COSTCO WHOLESALE W535", "Groceries"),
        ("NOFRILLS SAM'S #3611", "Groceries"),
        ("METRO 412 OTTAWA ON", "Groceries"),
        ("TIM HORTONS #2214", "Dining"),
        ("SQ *THE WREN BISTRO", "Uncategorized"),
        ("UBER EATS PENDING", "Dining"),
        ("DOORDASH*DASHPASS", "Dining"),
        ("UBER *TRIP HELP.UBER.COM", "Transit"),
        ("PRESTO AUTOLOAD", "Transit"),
        ("PETRO-CANADA 0317", "Transit"),
        ("METROLINX GO TRANSIT", "Transit"),
        ("AMZN MKTP CA*2K4L19", "Shopping"),
        ("CANADIAN TIRE #0123", "Shopping"),
        ("IKEA ETOBICOKE", "Shopping"),
        ("NETFLIX.COM", "Subscriptions"),
        ("SPOTIFY P1A2B3C4", "Subscriptions"),
        ("APPLE.COM/BILL", "Subscriptions"),
        ("HYDRO ONE NETWORKS PAP", "Utilities"),
        ("ROGERS ******9921 PAP", "Utilities"),
        ("ENBRIDGE GAS PAP", "Utilities"),
        ("BELLA PIZZERIA", "Uncategorized"),
        ("SHOPPERS DRUG MART #0841", "Health"),
        ("BAYVIEW DENTAL CENTRE", "Health"),
        ("AIR CANADA 0142118", "Travel"),
        ("AIRBNB * HMQ2X8", "Travel"),
        ("SQUARE ONE INS PAP", "Housing"),
        ("PAYPAL *8823", "Uncategorized"),
        ("POS PURCHASE 4471", "Uncategorized"),
    ])
    func commonCanadianMerchantsGetADefaultCategory(raw: String, categoryName: String) throws {
        let tracker = try LoonieTracker.inMemory()

        try tracker.importPurchases([raw])

        #expect(try tracker.transaction(raw).category.name == categoryName)
    }

    @Test func subscriptionsAreTaggedRecurring() throws {
        let tracker = try LoonieTracker.inMemory()

        try tracker.importPurchases(["NETFLIX.COM"])

        #expect(try tracker.transaction("NETFLIX.COM").tags == ["recurring"])
    }

    @Test func starterRulesAreAddedOnlyOnFirstLaunch() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("LoonieTracker.sqlite")

        let firstLaunch = try LoonieTracker(databaseAt: url)
        let starters = try firstLaunch.rules()
        let deleted = try #require(starters.first { $0.starterKey == "card-payments" })
        try firstLaunch.deleteRule(id: deleted.id)
        let mine = try firstLaunch.addRule(.description(contains: "ZORBA", RuleActions(addTags: ["greek"])))

        let secondLaunch = try LoonieTracker(databaseAt: url)

        let rules = try secondLaunch.rules()
        #expect(rules.map(\.id) == [mine.id] + starters.map(\.id).filter { $0 != deleted.id })
        #expect(!rules.contains { $0.starterKey == "card-payments" })
    }

    @Test func aStarterRuleIsAnOrdinaryRuleThatCanBeDeleted() throws {
        let tracker = try LoonieTracker.inMemory()
        try tracker.importPurchases(["NETFLIX.COM"])
        let subscriptions = try #require(try tracker.rules().first { $0.starterKey == "subscriptions" })

        try tracker.deleteRule(id: subscriptions.id)

        let listed = try tracker.transaction("NETFLIX.COM")
        #expect(listed.category.id == Category.uncategorizedID)
        #expect(listed.tags.isEmpty)
    }

    @Test func yourOwnRulesWinOverStarterRules() throws {
        let tracker = try LoonieTracker.inMemory()
        let travel = try tracker.categoryID(named: "Travel")

        try tracker.addRule(RuleDraft(name: "Work trip dinners", conditions: [.merchantName(.isAnyOf(["Tim Hortons"]))],
                                      actions: RuleActions(categoryID: travel)))
        try tracker.importPurchases(["TIM HORTONS #2214"])

        let listed = try tracker.transaction("TIM HORTONS #2214")
        #expect(listed.category.id == travel)
        #expect(listed.matchedRules.count == 2)
    }
}
