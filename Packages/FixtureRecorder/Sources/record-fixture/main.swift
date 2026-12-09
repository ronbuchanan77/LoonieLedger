// Records the positioned words of a Statement PDF as an anonymised JSON
// fixture for the Statement Reader's tests.
//
// Usage:
//   swift run --package-path Packages/FixtureRecorder record-fixture <statement.pdf> \
//       [--redact "JANE Q DOE"] [--redact "123 MAPLE ST"] … > fixture.json
//
// Anonymising keeps every word's position, so the fixture lays out exactly
// like the real Statement:
// - every word of each --redact phrase (names, address lines, anything else
//   personal) becomes Xs of the same length, wherever it appears;
// - every digit becomes 0, except in money amounts, day numbers (1–31) and
//   years, so account, card, reference and phone numbers are gone.
// Amounts and dates stay as printed. Read the output before committing it.

import Foundation
import PDFTextExtraction
import StatementReader

var arguments = Array(CommandLine.arguments.dropFirst())
var redacted: Set<String> = []
var pdfPath: String?
while !arguments.isEmpty {
    let argument = arguments.removeFirst()
    if argument == "--redact", !arguments.isEmpty {
        redacted.formUnion(arguments.removeFirst().split(separator: " ").map { Anonymiser.key(String($0)) })
    } else if pdfPath == nil, !argument.hasPrefix("-") {
        pdfPath = argument
    } else {
        pdfPath = nil
        break
    }
}
guard let pdfPath else {
    FileHandle.standardError.write(Data("Usage: record-fixture <statement.pdf> [--redact \"TEXT\"]… > fixture.json\n".utf8))
    exit(2)
}

let words: [PositionedWord]
do {
    words = try PDFWordExtractor.words(inPDFAt: URL(fileURLWithPath: pdfPath))
} catch {
    FileHandle.standardError.write(Data("Cannot open \(pdfPath) as a PDF.\n".utf8))
    exit(1)
}

let anonymiser = Anonymiser(redacted: redacted)
let anonymised = words.map { word in
    var word = word
    word.text = anonymiser.anonymise(word.text)
    // Hundredths of a point are plenty, and keep the fixture readable.
    func round(_ value: Double) -> Double { (value * 100).rounded() / 100 }
    word.box = WordBox(x: round(word.box.x), y: round(word.box.y), width: round(word.box.width), height: round(word.box.height))
    return word
}

// One word per line, so fixtures diff well.
let encoder = JSONEncoder()
encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
var output = "[\n"
for (index, word) in anonymised.enumerated() {
    output += "  " + String(decoding: try encoder.encode(word), as: UTF8.self)
    output += index == anonymised.count - 1 ? "\n" : ",\n"
}
output += "]\n"
FileHandle.standardOutput.write(Data(output.utf8))

let pages = Set(words.map(\.page)).count
FileHandle.standardError.write(Data("Recorded \(words.count) words on \(pages) page(s). Read the fixture before committing it.\n".utf8))

struct Anonymiser {
    let redacted: Set<String>

    /// How a word is compared with the --redact phrases: letters and digits only, any case.
    static func key(_ word: String) -> String {
        word.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    func anonymise(_ word: String) -> String {
        let key = Self.key(word)
        if !key.isEmpty, redacted.contains(key) { return String(repeating: "X", count: word.count) }
        if Self.isAmount(word) || Self.isDay(word) || Self.isYear(word) { return word }
        return String(word.map { $0.isASCII && $0.isNumber ? "0" : $0 })
    }

    /// "1,234.56", "$45.00", "12.30-", "-3.50".
    private static func isAmount(_ word: String) -> Bool {
        word.wholeMatch(of: /-?\$?\d{1,3}(,\d{3})*\.\d{2}-?|-?\$?\d+\.\d{2}-?/) != nil
    }

    /// "3", "31," as in "Feb 3" or "January 31, 2026".
    private static func isDay(_ word: String) -> Bool {
        guard let match = word.wholeMatch(of: /(\d{1,2})[,.]?/), let day = Int(match.1) else { return false }
        return (1...31).contains(day)
    }

    /// "2026", "2026," or "2026." as in a statement period.
    private static func isYear(_ word: String) -> Bool {
        word.wholeMatch(of: /(19|20)\d{2}[,.]?/) != nil
    }
}
