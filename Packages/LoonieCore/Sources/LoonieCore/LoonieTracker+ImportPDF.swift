import CryptoKit
import Foundation
import GRDB
import PDFTextExtraction
import StatementReader

extension LoonieTracker {
    /// Reads a PDF Statement (PDFKit adapter → Statement Reader) and imports it.
    /// A file imported before is skipped as a duplicate without being read.
    ///
    /// - Throws: only if the file can't be read from disk or the database
    ///   fails; a PDF that isn't a Statement is a `.couldNotBeRead` outcome.
    @discardableResult
    public func importStatementPDF(at url: URL) throws -> ImportOutcome {
        let data = try Data(contentsOf: url)
        let file = StatementFile(name: url.lastPathComponent, contentHash: Self.sha256(data))
        if try database.read({ try Self.isImported(fileHash: file.contentHash, in: $0) }) {
            return .skippedAsDuplicate(fileName: file.name)
        }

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

        return try importStatement(statement, from: file)
    }

    private static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
