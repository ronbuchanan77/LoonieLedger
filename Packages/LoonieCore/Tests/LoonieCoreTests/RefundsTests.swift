import Testing
import LoonieCore
import StatementReader

/// Refunds: a merchant Refund on a Credit Card is matched to the purchase it
/// belongs to and lowers Spend in that purchase's month and Category. The
/// test merchants are made up so no Starter Rule matches them.
@Suite("Refunds")
struct RefundsTests {
    let tracker: LoonieTracker
    let shopping: String
    let dining: String

    static let otherCard = ReadAccount(kind: .creditCard, name: "Scotia Gold American Express", lastFour: "9999")
    static let march = StatementMonth(iso: "2026-03")!
    static let april = StatementMonth(iso: "2026-04")!

    init() throws {
        tracker = try LoonieTracker.inMemory()
        shopping = try tracker.categoryID(named: "Shopping")
        dining = try tracker.categoryID(named: "Dining")
        try tracker.addRule(.description(contains: "GEARHAUS", RuleActions(categoryID: shopping)))
    }

    // MARK: Helpers

    /// Imports one Visa Statement holding `transactions`.
    @discardableResult
    func importVisa(_ transactions: [ReadTransaction], file: String, account: ReadAccount = Build.visa,
                    from start: String = "2026-01-01", to end: String = "2026-06-30") throws -> ImportedStatement {
        try #require(try tracker.importStatement(
            Build.statement(for: account, from: start, to: end, transactions), from: Build.file(file)
        ).added)
    }

    /// The one listed transaction on `iso` for `cents` (signed, as stored).
    func item(_ iso: String, _ cents: Int) throws -> TransactionListItem {
        let matches = try tracker.transactions().filter { $0.date.iso == iso && $0.amountCents == cents }
        #expect(matches.count == 1, "Expected one transaction on \(iso) for \(cents), found \(matches.count)")
        return try #require(matches.first)
    }

    /// The purchase a Refund is matched to, or nil.
    func purchaseID(matchedTo refund: TransactionListItem) throws -> String? {
        if case .matched(let purchase) = try tracker.refundStatus(forTransaction: refund.id) {
            return purchase.transactionID
        }
        return nil
    }

    func spend(_ month: StatementMonth) throws -> Int {
        try tracker.spendByMonth(months: 1, endingWith: month).first?.spendCents ?? 0
    }

    func spend(_ month: StatementMonth, category: String) throws -> Int {
        try tracker.spendByCategory(in: .month(month)).items.first { $0.id == category }?.spendCents ?? 0
    }

    // MARK: Matching

    @Test func anExactAmountIsPreferredOverAMoreRecentPurchase() throws {
        try importVisa([
            Build.purchase("2026-03-03", "GEARHAUS #12 TORONTO ON", 12_000),
            Build.purchase("2026-03-10", "GEARHAUS #12 TORONTO ON", 20_000),
            Build.refund("2026-04-03", "GEARHAUS #12 TORONTO ON", 12_000),
        ], file: "visa.pdf")

        #expect(try purchaseID(matchedTo: item("2026-04-03", -12_000)) == item("2026-03-03", 12_000).id)
    }

    @Test func withoutAnExactAmountTheMostRecentPurchaseIsMatched() throws {
        try importVisa([
            Build.purchase("2026-02-01", "GEARHAUS #12 TORONTO ON", 25_000),
            Build.purchase("2026-03-01", "GEARHAUS #12 TORONTO ON", 25_100),
            Build.refund("2026-04-03", "GEARHAUS #12 TORONTO ON", 10_000),
        ], file: "visa.pdf")

        #expect(try purchaseID(matchedTo: item("2026-04-03", -10_000)) == item("2026-03-01", 25_100).id)
    }

    @Test func ofSeveralExactAmountsTheMostRecentIsMatched() throws {
        try importVisa([
            Build.purchase("2026-02-01", "GEARHAUS #12 TORONTO ON", 5_000),
            Build.purchase("2026-03-01", "GEARHAUS #12 TORONTO ON", 5_000),
            Build.refund("2026-04-03", "GEARHAUS #12 TORONTO ON", 5_000),
        ], file: "visa.pdf")

        #expect(try purchaseID(matchedTo: item("2026-04-03", -5_000)) == item("2026-03-01", 5_000).id)
    }

    @Test func aPartialRefundIsMatchedAndThePurchaseShowsIt() throws {
        try importVisa([
            Build.purchase("2026-03-03", "GEARHAUS #12 TORONTO ON", 20_000),
            Build.refund("2026-04-03", "GEARHAUS #12 TORONTO ON", 5_000),
        ], file: "visa.pdf")

        let refund = try item("2026-04-03", -5_000)
        let purchase = try item("2026-03-03", 20_000)
        #expect(try purchaseID(matchedTo: refund) == purchase.id)
        #expect(try tracker.refundStatus(forTransaction: purchase.id) == .refunded(by: [
            RefundLink(transactionID: refund.id, date: Build.date("2026-04-03"), merchantName: "Gearhaus",
                       amountCents: 5_000, isSetByHand: false),
        ]))
        #expect(try spend(Self.march) == 15_000)
    }

    @Test func severalRefundsCanBeMatchedToOnePurchase() throws {
        try importVisa([
            Build.purchase("2026-03-03", "GEARHAUS #12 TORONTO ON", 20_000),
            Build.refund("2026-04-03", "GEARHAUS #12 TORONTO ON", 5_000),
            Build.refund("2026-04-09", "GEARHAUS #12 TORONTO ON", 15_000),
        ], file: "visa.pdf")

        let purchase = try item("2026-03-03", 20_000)
        #expect(try purchaseID(matchedTo: item("2026-04-03", -5_000)) == purchase.id)
        #expect(try purchaseID(matchedTo: item("2026-04-09", -15_000)) == purchase.id)
        #expect(try spend(Self.march) == 0)
        #expect(try spend(Self.april) == 0)
    }

    @Test func refundsNeverAddUpToMoreThanThePurchase() throws {
        try importVisa([
            Build.purchase("2026-03-03", "GEARHAUS #12 TORONTO ON", 20_000),
            Build.refund("2026-04-03", "GEARHAUS #12 TORONTO ON", 15_000),
            Build.refund("2026-04-09", "GEARHAUS #12 TORONTO ON", 10_000),
        ], file: "visa.pdf")

        #expect(try purchaseID(matchedTo: item("2026-04-03", -15_000)) == item("2026-03-03", 20_000).id)
        #expect(try tracker.refundStatus(forTransaction: item("2026-04-09", -10_000).id) == .unmatched)
    }

    @Test func aRefundMatchesWhatIsLeftOfAnotherPurchaseWhenTheFirstIsUsedUp() throws {
        try importVisa([
            Build.purchase("2026-02-03", "GEARHAUS #12 TORONTO ON", 30_000),
            Build.purchase("2026-03-03", "GEARHAUS #12 TORONTO ON", 20_000),
            Build.refund("2026-04-03", "GEARHAUS #12 TORONTO ON", 20_000),
            Build.refund("2026-04-09", "GEARHAUS #12 TORONTO ON", 10_000),
        ], file: "visa.pdf")

        #expect(try purchaseID(matchedTo: item("2026-04-03", -20_000)) == item("2026-03-03", 20_000).id)
        #expect(try purchaseID(matchedTo: item("2026-04-09", -10_000)) == item("2026-02-03", 30_000).id)
    }

    @Test func thePurchaseMustBeWithinThe120DaysBeforeTheRefund() throws {
        try importVisa([
            Build.purchase("2025-12-04", "GEARHAUS #12 TORONTO ON", 7_000), // 120 days before
            Build.purchase("2025-12-03", "GEARHAUS #12 TORONTO ON", 9_000), // 121 days before
            Build.refund("2026-04-03", "GEARHAUS #12 TORONTO ON", 7_000),
            Build.refund("2026-04-03", "GEARHAUS #12 TORONTO ON", 9_000),
            Build.refund("2026-04-03", "GEARHAUS #12 TORONTO ON", 100), // before any purchase
            Build.purchase("2026-04-05", "GEARHAUS #12 TORONTO ON", 100),
        ], file: "visa.pdf", from: "2025-12-01")

        #expect(try purchaseID(matchedTo: item("2026-04-03", -7_000)) == item("2025-12-04", 7_000).id)
        #expect(try tracker.refundStatus(forTransaction: item("2026-04-03", -9_000).id) == .unmatched)
        #expect(try tracker.refundStatus(forTransaction: item("2026-04-03", -100).id) == .unmatched)
    }

    @Test func thePurchaseMustBeOnTheSameCardAndAtTheSameMerchant() throws {
        try importVisa([Build.purchase("2026-03-03", "GEARHAUS #12 TORONTO ON", 20_000)],
                       file: "amex.pdf", account: Self.otherCard)
        try importVisa([
            Build.purchase("2026-03-04", "ZORBA TAVERNA TORONTO ON", 20_000),
            Build.refund("2026-04-03", "GEARHAUS #12 TORONTO ON", 20_000),
        ], file: "visa.pdf")

        #expect(try tracker.refundStatus(forTransaction: item("2026-04-03", -20_000).id) == .unmatched)
    }

    @Test func theMerchantIsComparedByItsCleanedName() throws {
        try importVisa([
            Build.purchase("2026-03-03", "GEARHAUS #12 TORONTO ON", 20_000),
            Build.refund("2026-04-03", "GEARHAUS #40 MISSISSAUGA ON", 20_000),
        ], file: "visa.pdf")

        #expect(try purchaseID(matchedTo: item("2026-04-03", -20_000)) == item("2026-03-03", 20_000).id)
    }

    @Test func aRefundImportedBeforeItsPurchaseIsMatchedWhenThePurchaseArrives() throws {
        try importVisa([Build.refund("2026-04-03", "GEARHAUS #12 TORONTO ON", 20_000)],
                       file: "april.pdf", from: "2026-04-01", to: "2026-04-30")
        try importVisa([Build.purchase("2026-03-03", "GEARHAUS #12 TORONTO ON", 20_000)],
                       file: "march.pdf", from: "2026-03-01", to: "2026-03-31")

        #expect(try purchaseID(matchedTo: item("2026-04-03", -20_000)) == item("2026-03-03", 20_000).id)
        #expect(try tracker.unmatchedRefunds().isEmpty)
    }

    // MARK: Spend

    @Test func aMatchedRefundLowersSpendInThePurchasesMonthAndCategory() throws {
        try importVisa([
            Build.purchase("2026-03-03", "GEARHAUS #12 TORONTO ON", 20_000),
            Build.purchase("2026-04-02", "ZORBA TAVERNA TORONTO ON", 3_000),
            Build.refund("2026-04-03", "GEARHAUS #12 TORONTO ON", 5_000),
        ], file: "visa.pdf")
        // The Refund's own Category, by a Rule, does not matter once matched.
        try tracker.addRule(.description(contains: "GEARHAUS #12", RuleActions(categoryID: dining)))
        try tracker.setCategory(shopping, forTransaction: try item("2026-03-03", 20_000).id)

        #expect(try spend(Self.march) == 15_000)
        #expect(try spend(Self.march, category: shopping) == 15_000)
        #expect(try spend(Self.april) == 3_000)
        #expect(try spend(Self.april, category: dining) == 0)
    }

    @Test func anUnmatchedRefundLowersSpendInItsOwnMonthAndCategoryAndIsAToDo() throws {
        try importVisa([
            Build.purchase("2026-04-02", "GEARHAUS #12 TORONTO ON", 9_000),
            Build.refund("2026-04-01", "GEARHAUS #12 TORONTO ON", 5_000),
        ], file: "visa.pdf")

        let refund = try item("2026-04-01", -5_000)
        #expect(try tracker.refundStatus(forTransaction: refund.id) == .unmatched)
        #expect(try spend(Self.april) == 4_000)
        #expect(try spend(Self.april, category: shopping) == 4_000)
        #expect(try tracker.unmatchedRefunds().map(\.id) == [refund.id])
        #expect(try tracker.transactions(matching: TransactionFilter(show: .unmatchedRefunds)).map(\.id) == [refund.id])
    }

    @Test func cashBackIsNeverMatchedAndNeverLowersSpend() throws {
        try importVisa([
            Build.purchase("2026-03-03", "CASH BACK REWARD", 2_500),
            Build.cashBack("2026-04-03", "CASH BACK REWARD", 2_500),
        ], file: "visa.pdf")

        let cashBack = try item("2026-04-03", -2_500)
        #expect(try tracker.refundStatus(forTransaction: cashBack.id) == nil)
        #expect(try tracker.refundStatus(forTransaction: item("2026-03-03", 2_500).id) == nil)
        #expect(try tracker.unmatchedRefunds().isEmpty)
        #expect(try spend(Self.march) == 2_500)
        #expect(try spend(Self.april) == 0)
        #expect(throws: RefundMatchError.notARefund) {
            try tracker.matchRefund(cashBack.id, toPurchase: try item("2026-03-03", 2_500).id)
        }
    }

    // MARK: The import result

    @Test func theImportResultSaysWhenARefundChangedAnEarlierMonth() throws {
        try importVisa([Build.purchase("2026-03-03", "GEARHAUS #12 TORONTO ON", 20_000)],
                       file: "march.pdf", from: "2026-03-01", to: "2026-03-31")
        #expect(try spend(Self.march) == 20_000)

        let april = try importVisa([
            Build.refund("2026-04-03", "GEARHAUS #12 TORONTO ON", 20_000),
            Build.refund("2026-04-05", "ZORBA TAVERNA TORONTO ON", 1_000),
        ], file: "april.pdf", from: "2026-04-01", to: "2026-04-30")

        let shoppingCategory = try #require(try tracker.categories().first { $0.id == shopping })
        #expect(april.refundsInEarlierMonths == [
            EarlierMonthRefunds(month: Self.march, category: shoppingCategory, refundCount: 1, amountCents: -20_000),
        ])
        #expect(try spend(Self.march) == 0)
        #expect(try spend(Self.april) == -1_000)
        // The Statement's own Spend is what its transactions add: both Refunds.
        #expect(april.spendCents == -21_000)
    }

    @Test func aRefundMatchedInItsOwnMonthIsNotReportedAsChangingAnEarlierMonth() throws {
        let statement = try importVisa([
            Build.purchase("2026-04-01", "GEARHAUS #12 TORONTO ON", 20_000),
            Build.refund("2026-04-03", "GEARHAUS #12 TORONTO ON", 20_000),
        ], file: "visa.pdf")

        #expect(statement.refundsInEarlierMonths.isEmpty)
    }

    // MARK: Change match and Not a refund for this

    @Test func changeMatchIsKeptThroughRuleReRunsAndLaterImports() throws {
        try importVisa([
            Build.purchase("2026-02-03", "GEARHAUS #12 TORONTO ON", 20_000),
            Build.purchase("2026-03-03", "GEARHAUS #12 TORONTO ON", 20_000),
            Build.refund("2026-04-03", "GEARHAUS #12 TORONTO ON", 20_000),
        ], file: "visa.pdf")
        let refund = try item("2026-04-03", -20_000)
        let february = try item("2026-02-03", 20_000)
        #expect(try tracker.refundMatchCandidates(forRefund: refund.id).map(\.id).contains(february.id))

        try tracker.matchRefund(refund.id, toPurchase: february.id)
        let rule = try tracker.addRule(.description(contains: "GEARHAUS", RuleActions(categoryID: dining)))
        try tracker.deleteRule(id: rule.id)
        try importVisa([Build.refund("2026-05-03", "ZORBA TAVERNA TORONTO ON", 1_000)],
                       file: "may.pdf", from: "2026-05-01", to: "2026-05-31")

        #expect(try tracker.refundStatus(forTransaction: refund.id) == .matched(to: RefundLink(
            transactionID: february.id, date: Build.date("2026-02-03"), merchantName: "Gearhaus",
            amountCents: 20_000, isSetByHand: true
        )))
        #expect(try spend(StatementMonth(iso: "2026-02")!) == 0)
        #expect(try spend(Self.march) == 20_000)
    }

    @Test func notARefundForThisIsKeptAndTakesItOffTheToDos() throws {
        try importVisa([
            Build.purchase("2026-03-03", "GEARHAUS #12 TORONTO ON", 20_000),
            Build.refund("2026-04-03", "GEARHAUS #12 TORONTO ON", 20_000),
        ], file: "april.pdf", from: "2026-03-01", to: "2026-04-30")
        let refund = try item("2026-04-03", -20_000)

        try tracker.unmatchRefund(refund.id)
        let rule = try tracker.addRule(.description(contains: "GEARHAUS", RuleActions(categoryID: dining)))
        try tracker.deleteRule(id: rule.id)
        // A purchase that would match arrives later.
        try importVisa([Build.purchase("2026-02-03", "GEARHAUS #12 TORONTO ON", 20_000)],
                       file: "feb.pdf", from: "2026-02-01", to: "2026-02-28")

        #expect(try tracker.refundStatus(forTransaction: refund.id) == .unmatchedByHand)
        #expect(try tracker.refundStatus(forTransaction: item("2026-03-03", 20_000).id) == nil)
        #expect(try tracker.unmatchedRefunds().isEmpty)
        #expect(try spend(Self.march) == 20_000)
        #expect(try spend(Self.april) == -20_000)
    }

    @Test func changeMatchCannotRefundMoreThanIsLeftOfThePurchase() throws {
        try importVisa([
            Build.purchase("2026-03-03", "GEARHAUS #12 TORONTO ON", 20_000),
            Build.purchase("2026-03-04", "ZORBA TAVERNA TORONTO ON", 3_000),
            Build.refund("2026-04-03", "GEARHAUS #12 TORONTO ON", 5_000),
        ], file: "visa.pdf")
        let refund = try item("2026-04-03", -5_000)
        let small = try item("2026-03-04", 3_000)

        #expect(!(try tracker.refundMatchCandidates(forRefund: refund.id).map(\.id).contains(small.id)))
        #expect(throws: RefundMatchError.moreThanThePurchase) {
            try tracker.matchRefund(refund.id, toPurchase: small.id)
        }
        #expect(try purchaseID(matchedTo: refund) == item("2026-03-03", 20_000).id)
    }

    @Test func changeMatchFromTheToDoMatchesAnUnmatchedRefund() throws {
        try importVisa([
            Build.purchase("2026-03-03", "ZORBA TAVERNA TORONTO ON", 9_000),
            Build.refund("2026-04-03", "GEARHAUS #12 TORONTO ON", 5_000),
        ], file: "visa.pdf")
        let refund = try item("2026-04-03", -5_000)

        try tracker.matchRefund(refund.id, toPurchase: try item("2026-03-03", 9_000).id)

        #expect(try tracker.unmatchedRefunds().isEmpty)
        #expect(try spend(Self.march) == 4_000)
    }

    @Test func removingThePurchasesStatementLeavesTheRefundUnmatched() throws {
        let march = try importVisa([Build.purchase("2026-03-03", "GEARHAUS #12 TORONTO ON", 20_000)],
                                   file: "march.pdf", from: "2026-03-01", to: "2026-03-31")
        try importVisa([Build.refund("2026-04-03", "GEARHAUS #12 TORONTO ON", 20_000)],
                       file: "april.pdf", from: "2026-04-01", to: "2026-04-30")

        try tracker.removeStatement(id: march.statementID)

        let refund = try item("2026-04-03", -20_000)
        #expect(try tracker.refundStatus(forTransaction: refund.id) == .unmatched)
        #expect(try tracker.unmatchedRefunds().map(\.id) == [refund.id])
        #expect(try spend(Self.april) == -20_000)
    }

    // MARK: Excluded purchases

    @Test func aRefundOfAnExcludedPurchaseIsExcludedWithTheSameReasonAndNote() throws {
        try importVisa([Build.purchase("2026-03-03", "GEARHAUS #12 TORONTO ON", 20_000)],
                       file: "march.pdf", from: "2026-03-01", to: "2026-03-31")
        try tracker.exclude(transaction: try item("2026-03-03", 20_000).id, reason: .workExpense, note: "Calgary trip")

        try importVisa([
            Build.purchase("2026-04-01", "ZORBA TAVERNA TORONTO ON", 3_000),
            Build.refund("2026-04-03", "GEARHAUS #12 TORONTO ON", 20_000),
        ], file: "april.pdf", from: "2026-04-01", to: "2026-04-30")
        let rule = try tracker.addRule(.description(contains: "GEARHAUS", RuleActions(categoryID: dining)))
        try tracker.deleteRule(id: rule.id)

        #expect(try item("2026-04-03", -20_000).exclusion?.reason == .workExpense)
        #expect(try item("2026-04-03", -20_000).exclusion?.note == "Calgary trip")
        #expect(try spend(Self.march) == 0)
        #expect(try spend(Self.april) == 3_000)
    }

    @Test func theRefundFollowsWhenThePurchaseIsExcludedOrPutBackLater() throws {
        try importVisa([
            Build.purchase("2026-03-03", "GEARHAUS #12 TORONTO ON", 20_000),
            Build.refund("2026-04-03", "GEARHAUS #12 TORONTO ON", 5_000),
        ], file: "visa.pdf")
        let purchase = try item("2026-03-03", 20_000)

        try tracker.exclude(transaction: purchase.id, reason: .paidBack, note: "Sam paid")
        #expect(try item("2026-04-03", -5_000).exclusion?.reason == .paidBack)
        #expect(try item("2026-04-03", -5_000).exclusion?.note == "Sam paid")
        #expect(try spend(Self.march) == 0)

        try tracker.putBack(transaction: purchase.id)
        #expect(try item("2026-04-03", -5_000).exclusion == nil)
        #expect(try spend(Self.march) == 15_000)
    }

    @Test func aRefundFollowsAPurchaseExcludedByARule() throws {
        try tracker.addRule(.description(contains: "GEARHAUS #12", RuleActions(exclude: .notMine)))
        try importVisa([
            Build.purchase("2026-03-03", "GEARHAUS #12 TORONTO ON", 20_000),
            Build.refund("2026-04-03", "GEARHAUS #40 MISSISSAUGA ON", 5_000),
        ], file: "visa.pdf")

        #expect(try item("2026-04-03", -5_000).exclusion?.reason == .notMine)
        #expect(try spend(Self.march) == 0)
        #expect(try spend(Self.april) == 0)
    }

    @Test func unmatchingARefundOfAnExcludedPurchasePutsItBackInSpend() throws {
        try importVisa([
            Build.purchase("2026-03-03", "GEARHAUS #12 TORONTO ON", 20_000),
            Build.refund("2026-04-03", "GEARHAUS #12 TORONTO ON", 5_000),
        ], file: "visa.pdf")
        try tracker.exclude(transaction: try item("2026-03-03", 20_000).id, reason: .workExpense)

        try tracker.unmatchRefund(try item("2026-04-03", -5_000).id)

        #expect(try item("2026-04-03", -5_000).exclusion == nil)
        #expect(try spend(Self.april) == -5_000)
    }

    // MARK: Excluded with its purchase (story 36)

    @Test func aRefundOfAPurchaseExcludedByHandSaysItIsExcludedWithItsPurchase() throws {
        try importVisa([
            Build.purchase("2026-03-03", "GEARHAUS #12 TORONTO ON", 20_000),
            Build.refund("2026-04-03", "GEARHAUS #12 TORONTO ON", 5_000),
        ], file: "visa.pdf")
        let purchase = try item("2026-03-03", 20_000)
        try tracker.exclude(transaction: purchase.id, reason: .workExpense, note: "Calgary trip")

        let refund = try item("2026-04-03", -5_000)
        #expect(refund.exclusion?.by == .purchase(transactionID: purchase.id))
        #expect(try item("2026-03-03", 20_000).exclusion?.by == .hand)
        let listed = try tracker.excludedTransactions().flatMap(\.transactions).first { $0.id == refund.id }
        #expect(listed?.exclusion?.by == .purchase(transactionID: purchase.id))
    }

    @Test func aRefundOfAPurchaseExcludedByARuleSaysItIsExcludedWithItsPurchase() throws {
        try tracker.addRule(.description(contains: "GEARHAUS #12", RuleActions(exclude: .notMine)))
        try importVisa([
            Build.purchase("2026-03-03", "GEARHAUS #12 TORONTO ON", 20_000),
            Build.refund("2026-04-03", "GEARHAUS #40 MISSISSAUGA ON", 5_000),
        ], file: "visa.pdf")
        let purchase = try item("2026-03-03", 20_000)

        #expect(try item("2026-04-03", -5_000).exclusion?.by == .purchase(transactionID: purchase.id))
        #expect(try item("2026-04-03", -5_000).exclusion?.reason == .notMine)
    }

    @Test func puttingBackARefundOfAPurchaseExcludedByHandPutsThePurchaseBackToo() throws {
        try importVisa([
            Build.purchase("2026-03-03", "GEARHAUS #12 TORONTO ON", 20_000),
            Build.refund("2026-04-03", "GEARHAUS #12 TORONTO ON", 5_000),
        ], file: "visa.pdf")
        let purchase = try item("2026-03-03", 20_000)
        try tracker.exclude(transaction: purchase.id, reason: .workExpense, note: "Calgary hotel")

        try tracker.putBack(transaction: try item("2026-04-03", -5_000).id)

        #expect(try item("2026-03-03", 20_000).exclusion == nil)
        #expect(try item("2026-04-03", -5_000).exclusion == nil)
        #expect(try spend(Self.march) == 15_000)
        #expect(try spend(Self.march, category: shopping) == 15_000)
        #expect(try tracker.excludedTotal(in: .month(Self.march)).cents == 0)
    }

    @Test func puttingBackARefundOfAPurchaseExcludedByARulePutsThePurchaseBackToo() throws {
        // The Rule matches the Refund as well as the purchase.
        try tracker.addRule(.description(contains: "GEARHAUS #12", RuleActions(exclude: .workExpense)))
        try importVisa([
            Build.purchase("2026-03-03", "GEARHAUS #12 TORONTO ON", 20_000),
            Build.refund("2026-04-03", "GEARHAUS #12 TORONTO ON", 5_000),
        ], file: "visa.pdf")

        try tracker.putBack(transaction: try item("2026-04-03", -5_000).id)
        let rerun = try tracker.addRule(.description(contains: "GEARHAUS", RuleActions(categoryID: dining)))
        try tracker.deleteRule(id: rerun.id)

        #expect(try item("2026-03-03", 20_000).exclusion == nil)
        #expect(try item("2026-04-03", -5_000).exclusion == nil)
        #expect(try spend(Self.march) == 15_000)
        #expect(try spend(Self.april) == 0)
    }

    @Test func aRefundPutBackByHandIsExcludedWhenItsPurchaseIsExcludedLater() throws {
        try importVisa([
            Build.purchase("2026-03-03", "GEARHAUS #12 TORONTO ON", 20_000),
            Build.refund("2026-04-03", "GEARHAUS #12 TORONTO ON", 5_000),
        ], file: "visa.pdf")
        let purchase = try item("2026-03-03", 20_000)
        try tracker.putBack(transaction: try item("2026-04-03", -5_000).id)

        try tracker.exclude(transaction: purchase.id, reason: .workExpense)

        #expect(try item("2026-04-03", -5_000).exclusion?.by == .purchase(transactionID: purchase.id))
        #expect(try spend(Self.march) == 0)
        #expect(try spend(Self.march, category: shopping) == 0)
    }

    @Test func aRefundExcludedByHandKeepsItsOwnReasonWhenItsPurchaseIsExcluded() throws {
        try importVisa([
            Build.purchase("2026-03-03", "GEARHAUS #12 TORONTO ON", 20_000),
            Build.refund("2026-04-03", "GEARHAUS #12 TORONTO ON", 5_000),
        ], file: "visa.pdf")
        let purchase = try item("2026-03-03", 20_000)
        try tracker.exclude(transaction: try item("2026-04-03", -5_000).id, reason: .paidBack, note: "Sam")

        try tracker.exclude(transaction: purchase.id, reason: .workExpense)

        #expect(try item("2026-04-03", -5_000).exclusion == Exclusion(reason: .paidBack, note: "Sam", by: .hand))
        #expect(try spend(Self.march) == 0)
    }
}
