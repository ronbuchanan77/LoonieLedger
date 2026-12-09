import Foundation
import Testing
import LoonieCore
import StatementReader

/// The one end-to-end check: a real PDF through the PDFKit adapter, the
/// Statement Reader and the Core. The PDF is drawn by
/// `scripts/make-sample-statement.swift` (made-up data, no real Statement).
@Suite("Smoke test")
struct SmokeTests {
    @Test func aSampleChequingPDFIsImportedAndListed() throws {
        let url = try #require(Bundle.module.url(
            forResource: "sample-chequing-statement", withExtension: "pdf", subdirectory: "Resources"
        ))
        let tracker = try LoonieTracker.inMemory()

        let outcome = try tracker.importStatementPDF(at: url)

        guard case .added(let result) = outcome else {
            Issue.record("Expected the sample to be imported, got \(outcome)")
            return
        }
        #expect(result.account.name == "Basic Bank Account")
        #expect(result.account.lastFour == "2345")
        #expect(result.statementMonth == StatementMonth(year: 2026, month: 2))
        #expect(result.transactionsAdded == 4)

        let listed = try tracker.transactions()
        #expect(listed.map(\.rawDescription) == [
            "POS Purchase TIM HORTONS #2231",
            "Bill Payment ROGERS WIRELESS",
            "POS Purchase SHOPPERS DRUG MART #0841",
            "POS Purchase LOBLAWS #1032",
        ])
        #expect(listed.map(\.amountCents) == [350, 12005, 1230, 4567])
        #expect(listed.first?.date == CalendarDate(year: 2026, month: 2, day: 21))
    }

    @Test func theSamePDFTwiceIsSkippedAsADuplicate() throws {
        let url = try #require(Bundle.module.url(
            forResource: "sample-chequing-statement", withExtension: "pdf", subdirectory: "Resources"
        ))
        let tracker = try LoonieTracker.inMemory()
        try tracker.importStatementPDF(at: url)

        let again = try tracker.importStatementPDF(at: url)

        #expect(again == .skippedAsDuplicate(fileName: "sample-chequing-statement.pdf"))
        #expect(try tracker.transactions().count == 4)
    }

    @Test func aPDFThatIsNotAStatementCannotBeRead() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).pdf")
        try Data("not a pdf".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let tracker = try LoonieTracker.inMemory()

        let outcome = try tracker.importStatementPDF(at: url)

        guard case .couldNotBeRead = outcome else {
            Issue.record("Expected could not be read, got \(outcome)")
            return
        }
        #expect(try tracker.transactions().isEmpty)
    }
}
