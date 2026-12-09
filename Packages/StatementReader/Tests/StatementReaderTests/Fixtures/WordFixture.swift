import StatementReader

/// Builds hand-written positioned-word fixtures.
///
/// Each line is a list of text runs placed at an x-position. Runs are split on
/// spaces into words of a fixed character width, the way a PDF's text layer
/// gives them. Coordinates follow `PositionedWord`: top-left origin, y down.
struct WordFixture {
    static let characterWidth = 5.0
    static let lineHeight = 10.0

    private(set) var words: [PositionedWord] = []

    /// Adds one line. `runs` are `(x, text)` pairs; `x` is the left edge.
    mutating func line(page: Int = 1, y: Double, _ runs: (Double, String)...) {
        for (x, text) in runs { add(page: page, x: x, y: y, text: text) }
    }

    /// Adds a run whose right edge sits at `rightX` (right-aligned numbers).
    mutating func rightAligned(page: Int = 1, rightX: Double, y: Double, _ text: String) {
        add(page: page, x: rightX - Double(text.count) * Self.characterWidth, y: y, text: text)
    }

    private mutating func add(page: Int, x: Double, y: Double, text: String) {
        var cursor = x
        for word in text.split(separator: " ", omittingEmptySubsequences: false) {
            let width = Double(word.count) * Self.characterWidth
            if !word.isEmpty {
                words.append(PositionedWord(
                    text: String(word),
                    page: page,
                    box: WordBox(x: cursor, y: y, width: width, height: Self.lineHeight)
                ))
            }
            cursor += width + Self.characterWidth
        }
    }
}
