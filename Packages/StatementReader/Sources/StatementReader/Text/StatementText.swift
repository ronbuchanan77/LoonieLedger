/// The words of a PDF grouped into lines, top to bottom, page by page.
struct StatementText {
    let lines: [TextLine]

    init(_ words: [PositionedWord]) {
        let sorted = words
            .filter { !$0.text.trimmingWhitespace.isEmpty }
            .sorted { ($0.page, $0.box.midY, $0.box.minX) < ($1.page, $1.box.midY, $1.box.minX) }

        var lines: [TextLine] = []
        var current: [PositionedWord] = []
        for word in sorted {
            if let first = current.first,
               first.page == word.page,
               abs(word.box.midY - Self.midY(of: current)) <= Self.sameLineTolerance(first, word) {
                current.append(word)
            } else {
                if !current.isEmpty { lines.append(TextLine(current)) }
                current = [word]
            }
        }
        if !current.isEmpty { lines.append(TextLine(current)) }
        self.lines = lines
    }

    var mentionsScotiabank: Bool {
        lines.contains { $0.text.lowercased().contains("scotiabank") }
    }

    /// The first statement period printed as "<date> to <date>"; see
    /// `DateText.period(in:)`.
    var statementPeriod: (start: CalendarDate, end: CalendarDate)? {
        lines.lazy.compactMap { DateText.period(in: $0.text) }.first
    }

    /// The last four digits on the "Account number" line, which may be masked
    /// ("4537 XXXX XXXX 1234"); the rest of the number is never kept. Some
    /// Statements (Amex) print it as "Account #" instead.
    var accountLastFour: String? {
        for line in lines {
            let lowered = line.text.lowercased()
            guard let range = lowered.firstRange(of: "account number")
                ?? lowered.firstRange(of: "account no")
                ?? lowered.firstRange(of: "account #") else { continue }
            let digits = lowered[range.upperBound...].filter(\.isASCIIDigit)
            if digits.count >= 4 { return String(digits.suffix(4)) }
        }
        return nil
    }

    private static func midY(of words: [PositionedWord]) -> Double {
        words.map(\.box.midY).reduce(0, +) / Double(words.count)
    }

    private static func sameLineTolerance(_ a: PositionedWord, _ b: PositionedWord) -> Double {
        max(min(a.box.height, b.box.height) * 0.4, 1)
    }
}

/// Words that share a baseline on one page, left to right.
struct TextLine {
    let page: Int
    let words: [PositionedWord]

    init(_ words: [PositionedWord]) {
        self.page = words[0].page
        self.words = words.sorted { $0.box.minX < $1.box.minX }
    }

    var text: String { words.map(\.text).joined(separator: " ") }
    var midY: Double { words.map(\.box.midY).reduce(0, +) / Double(words.count) }
    /// The tallest word's height.
    var height: Double { words.map(\.box.height).max() ?? 0 }
}

extension String {
    var trimmingWhitespace: String {
        String(drop(while: \.isWhitespace).reversed().drop(while: \.isWhitespace).reversed())
    }
}
