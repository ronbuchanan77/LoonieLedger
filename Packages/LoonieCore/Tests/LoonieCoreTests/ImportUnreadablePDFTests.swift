import CoreGraphics
import Foundation
import Testing
import LoonieCore
import StatementReader

/// A PDF that opens but holds no Statement is reported as "could not be
/// read", with the Statement Reader's reason, and imports nothing.
@Suite("Importing a PDF that could not be read")
struct ImportUnreadablePDFTests {
    @Test func aBlankPDFCouldNotBeReadBecauseItHasNoText() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).pdf")
        try Self.writeBlankPDF(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let tracker = try LoonieTracker.inMemory()

        let outcome = try tracker.importStatementPDF(at: url)

        #expect(outcome == .couldNotBeRead(reason: CouldNotBeRead.noText.message))
        #expect(try tracker.transactions().isEmpty)
    }

    /// One empty US Letter page, with no text layer.
    private static func writeBlankPDF(to url: URL) throws {
        var mediaBox = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = try #require(CGContext(url as CFURL, mediaBox: &mediaBox, nil))
        context.beginPDFPage(nil)
        context.endPDFPage()
        context.closePDF()
    }
}
