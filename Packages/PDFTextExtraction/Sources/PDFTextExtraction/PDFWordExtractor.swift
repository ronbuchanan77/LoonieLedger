import Foundation
import PDFKit
import StatementReader

public enum PDFTextExtractionError: Error, Equatable, Sendable {
    /// The file isn't a PDF PDFKit can open (or is locked).
    case cannotOpen
}

/// Turns each page of a PDF into positioned words: text plus bounding box.
///
/// Words are split on whitespace, and also where two characters on one line
/// are far apart (PDFs often place table columns with no space between them)
/// or sit on different lines. Boxes are flipped from PDFKit's bottom-left
/// origin to the top-left origin `PositionedWord` uses.
public enum PDFWordExtractor {
    public static func words(inPDFAt url: URL) throws(PDFTextExtractionError) -> [PositionedWord] {
        guard let document = PDFDocument(url: url), !document.isLocked else { throw .cannotOpen }
        return words(in: document)
    }

    public static func words(inPDFData data: Data) throws(PDFTextExtractionError) -> [PositionedWord] {
        guard let document = PDFDocument(data: data), !document.isLocked else { throw .cannotOpen }
        return words(in: document)
    }

    public static func words(in document: PDFDocument) -> [PositionedWord] {
        var words: [PositionedWord] = []
        for pageIndex in 0..<document.pageCount {
            guard let page = document.page(at: pageIndex) else { continue }
            words += self.words(on: page, pageNumber: pageIndex + 1)
        }
        return words
    }

    private static func words(on page: PDFPage, pageNumber: Int) -> [PositionedWord] {
        guard let string = page.string, !string.isEmpty else { return [] }
        let bounds = page.bounds(for: .mediaBox)
        let characters = string as NSString

        var words: [PositionedWord] = []
        var text = ""
        var box = CGRect.null

        func finishWord() {
            if !text.isEmpty, !box.isNull {
                words.append(PositionedWord(
                    text: text,
                    page: pageNumber,
                    box: WordBox(
                        x: Double(box.minX - bounds.minX),
                        y: Double(bounds.maxY - box.maxY),
                        width: Double(box.width),
                        height: Double(box.height)
                    )
                ))
            }
            text = ""
            box = .null
        }

        // Walk UTF-16 units so indices match PDFKit's character indices.
        for index in 0..<characters.length {
            let unit = characters.character(at: index)
            guard let scalar = Unicode.Scalar(unit) else {
                // Half of a surrogate pair: keep it with the current word.
                text += String(utf16CodeUnits: [unit], count: 1)
                continue
            }
            if CharacterSet.whitespacesAndNewlines.contains(scalar) {
                finishWord()
                continue
            }
            // `characterBounds(at:)` skips the line breaks PDFKit adds to
            // `string`, so its indices drift; a one-character selection
            // uses the same indices as `string`.
            let charBox = page.selection(for: NSRange(location: index, length: 1))?.bounds(for: page) ?? .null
            if !box.isNull, startsNewWord(charBox, after: box) { finishWord() }
            text.unicodeScalars.append(scalar)
            if !charBox.isNull, charBox.width > 0 || charBox.height > 0 { box = box.union(charBox) }
        }
        finishWord()
        return words
    }

    /// A character starts a new word when it isn't on the same line as the
    /// word so far, or sits well to the right of it.
    private static func startsNewWord(_ character: CGRect, after word: CGRect) -> Bool {
        guard !character.isNull, character.width > 0 || character.height > 0 else { return false }
        let lineHeight = max(word.height, character.height, 1)
        let sameLine = abs(character.midY - word.midY) < lineHeight * 0.5
        let gap = character.minX - word.maxX
        return !sameLine || gap > lineHeight * 0.3 || gap < -lineHeight
    }
}
