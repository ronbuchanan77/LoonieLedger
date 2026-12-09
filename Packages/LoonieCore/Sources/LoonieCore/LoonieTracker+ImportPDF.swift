import CryptoKit
import Foundation
import PDFTextExtraction
import StatementReader

/// What happened to one PDF.
public enum PDFImportOutcome: Hashable, Sendable {
    case imported(ImportedStatement)
    /// Not a readable Scotiabank Statement; the reason is a sentence for the user.
    case couldNotBeRead(reason: String)
}

extension LoonieTracker {
    /// Reads a PDF Statement (PDFKit adapter → Statement Reader) and imports it.
    ///
    /// - Throws: only if the file can't be read from disk or the database
    ///   fails; a PDF that isn't a Statement is a `.couldNotBeRead` outcome.
    public func importStatementPDF(at url: URL) throws -> PDFImportOutcome {
        let data = try Data(contentsOf: url)
        let words: [PositionedWord]
        do {
            words = try PDFWordExtractor.words(inPDFData: data)
        } catch {
            return .couldNotBeRead(reason: "This file isn't a PDF that can be opened.")
        }

        let statement: ReadStatement
        do {
            statement = try StatementReader().read(words)
        } catch {
            return .couldNotBeRead(reason: error.message)
        }

        let file = StatementFile(name: url.lastPathComponent, contentHash: Self.sha256(data))
        return .imported(try importStatement(statement, from: file))
    }

    private static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
