import Testing
import LoonieCore
import StatementReader

/// Marking a work trip: one Account's transactions over a date range, the
/// ticked ones Excluded together as Work expense with the trip name.
@Suite("Work trips")
struct WorkTripTests {
    let tracker: LoonieTracker
    let visaID: String

    init() throws {
        tracker = try LoonieTracker.inMemory()
        try tracker.importStatement(Build.statement(for: Build.visa, from: "2026-02-01", to: "2026-02-28", [
            Build.purchase("2026-02-09", "BEFORE THE TRIP", 1000),
            Build.purchase("2026-02-10", "CALGARY HOTEL", 30000),
            Build.purchase("2026-02-11", "ZORBA TAVERNA", 4500),
            Build.purchase("2026-02-12", "CALGARY TAXI", 2500),
            Build.purchase("2026-02-13", "AFTER THE TRIP", 1000),
        ]), from: Build.file("visa-feb.pdf"))
        try tracker.importStatement(Build.statement(for: Build.chequing, from: "2026-02-01", to: "2026-02-28", [
            Build.purchase("2026-02-11", "CHEQUING DURING THE TRIP", 2000),
        ]), from: Build.file("chequing-feb.pdf"))
        visaID = try #require(try tracker.accounts().first { $0.name == Build.visa.name }?.id)
    }

    @Test func theTripListsThatAccountsTransactionsFromTheFromDateToTheToDate() throws {
        let listed = try tracker.transactions(inAccount: visaID, from: Build.date("2026-02-10"), to: Build.date("2026-02-12"))

        #expect(listed.map(\.rawDescription) == ["CALGARY TAXI", "ZORBA TAVERNA", "CALGARY HOTEL"])
    }

    @Test func aRangeEndingBeforeItStartsListsNothing() throws {
        #expect(try tracker.transactions(inAccount: visaID, from: Build.date("2026-02-12"), to: Build.date("2026-02-10")).isEmpty)
    }

    @Test func alreadyExcludedTransactionsAreListedWithTheirExclusion() throws {
        try tracker.exclude(transaction: try tracker.transaction("ZORBA TAVERNA").id, reason: .notMine, note: "Sister's")

        let listed = try tracker.transactions(inAccount: visaID, from: Build.date("2026-02-10"), to: Build.date("2026-02-12"))

        #expect(listed.map(\.exclusion) == [nil, Exclusion(reason: .notMine, note: "Sister's", by: .hand), nil])
    }

    @Test func markingTheTripExcludesTheTickedOnesAsWorkExpenseWithTheTripName() throws {
        let ticked = try ["CALGARY HOTEL", "CALGARY TAXI"].map { try tracker.transaction($0).id }

        try tracker.markWorkTrip(named: " Calgary trip ", transactions: ticked)

        let listed = try tracker.transactions(inAccount: visaID, from: Build.date("2026-02-10"), to: Build.date("2026-02-12"))
        let calgary = Exclusion(reason: .workExpense, note: "Calgary trip", by: .hand)
        #expect(listed.map(\.exclusion) == [calgary, nil, calgary])
    }

    @Test func markingTheTripLeavesAlreadyExcludedTransactionsAsTheyWere() throws {
        let zorba = try tracker.transaction("ZORBA TAVERNA").id
        try tracker.exclude(transaction: zorba, reason: .notMine, note: "Sister's")

        try tracker.markWorkTrip(named: "Calgary trip", transactions: [zorba, try tracker.transaction("CALGARY TAXI").id])

        #expect(try tracker.transaction("ZORBA TAVERNA").exclusion == Exclusion(reason: .notMine, note: "Sister's", by: .hand))
        #expect(try tracker.transaction("CALGARY TAXI").exclusion == Exclusion(reason: .workExpense, note: "Calgary trip", by: .hand))
    }

    @Test func markingATripWithAnUnknownTransactionChangesNothing() throws {
        let taxi = try tracker.transaction("CALGARY TAXI").id

        #expect(throws: HandEditError.unknownTransaction("nope")) {
            try tracker.markWorkTrip(named: "Calgary trip", transactions: [taxi, "nope"])
        }
        #expect(try tracker.transaction("CALGARY TAXI").exclusion == nil)
    }
}
