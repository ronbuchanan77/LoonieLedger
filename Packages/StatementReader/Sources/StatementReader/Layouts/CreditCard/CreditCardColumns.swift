/// The columns of a Visa transaction table, found from the x-positions of its
/// header words: Ref. #, Trans. date, Post date, Details, Amount.
///
/// A section in Canadian dollars has one Amount column. A U.S. dollar section
/// has two, "Amount (USD)" and "Amount (CAD)"; the CAD one is what the card
/// was charged. Amounts are right-aligned under their headers, so each number
/// goes to the amount column whose right edge is nearest its own.
///
/// A header that also names withdrawals, deposits or a balance is a Bank
/// Account table, not a card one.
struct CreditCardColumns {
    let page: Int
    /// The bottom edge of the header; the table's rows sit below it.
    let headerBottom: Double
    let details: WordBox
    /// The x Canadian-dollar amounts are right-aligned to.
    let cadRightEdge: Double
    /// The x U.S.-dollar amounts are right-aligned to, in a USD section.
    let usdRightEdge: Double?

    /// Recognises a table header starting at `lines[index]`, and says how
    /// many lines it takes up. Nil if no header starts there.
    static func header(in lines: [TextLine], at index: Int) -> (columns: CreditCardColumns, lineCount: Int)? {
        guard lines[index].words.contains(where: { isHeaderWord($0.text) }) else { return nil }
        var band: [TextLine] = []
        for line in lines[index...].prefix(maximumHeaderLines) {
            if let last = band.last {
                guard line.page == last.page, line.midY - last.midY <= last.height * 1.5 else { break }
            }
            band.append(line)
            if let columns = CreditCardColumns(band: band) { return (columns, band.count) }
        }
        return nil
    }

    private static let maximumHeaderLines = 3

    private init?(band: [TextLine]) {
        let words = band.flatMap(\.words)
        let lowered = words.map { $0.text.lowercased() }
        let bankWords = ["withdraw", "deposit", "debit", "balance"]
        guard !lowered.contains(where: { word in bankWords.contains { word.hasPrefix($0) } }) else { return nil }

        guard let date = words.first(where: { $0.text.lowercased() == "date" }),
              let details = words.first(where: { word in
                  let text = word.text.lowercased()
                  return (text.hasPrefix("detail") || text.hasPrefix("description") || text.hasPrefix("transaction"))
                      && word.box.minX > date.box.maxX
              }) else { return nil }
        let amounts = words.filter { $0.text.lowercased().hasPrefix("amount") && $0.box.minX > details.box.maxX }
        guard !amounts.isEmpty else { return nil }

        // Each Amount header with the unit marker printed right after it,
        // such as "($)", "(USD)" or "(CAD)".
        let columns = amounts.map { keyword -> (rightEdge: Double, isUSD: Bool) in
            let marker = words.first { word in
                word.text.hasPrefix("(") && abs(word.box.midY - keyword.box.midY) < keyword.box.height / 2
                    && word.box.minX >= keyword.box.maxX && word.box.minX - keyword.box.maxX <= keyword.box.height
            }
            let unit = marker?.text.uppercased() ?? ""
            return (marker?.box.maxX ?? keyword.box.maxX, unit.contains("US"))
        }
        guard let cad = columns.last(where: { !$0.isUSD }) else { return nil }

        self.page = band[0].page
        self.headerBottom = words.map(\.box.maxY).max() ?? band[0].midY
        self.details = details.box
        self.cadRightEdge = cad.rightEdge
        self.usdRightEdge = columns.first(where: \.isUSD)?.rightEdge
    }

    private static func isHeaderWord(_ text: String) -> Bool {
        let lowered = text.lowercased()
        return ["date", "detail", "description", "transaction", "amount"].contains { lowered.hasPrefix($0) }
    }

    /// Whether a line sits in this table: same page, below the header.
    func contains(_ line: TextLine) -> Bool {
        line.page == page && line.midY > headerBottom
    }

    /// One table line split into its cells.
    struct Row {
        /// Everything left of Details: the reference number and both dates.
        var dateText: String
        var details: String
        var cadCents: Int?
        var usdCents: Int?
    }

    func row(_ line: TextLine) -> Row {
        var dateWords: [String] = []
        var detailWords: [String] = []
        var row = Row(dateText: "", details: "")

        let words = line.words
        var index = 0
        while index < words.count {
            let word = words[index]
            index += 1
            if word.box.maxX < details.minX {
                dateWords.append(word.text)
            } else if let cents = MoneyText.cents(word.text), let isUSD = amountColumn(for: word.box) {
                // A credit's minus may be printed as a word of its own just after the amount.
                var signed = cents
                if index < words.count, Self.isDetachedMinus(words[index], after: word) {
                    signed = -abs(cents)
                    index += 1
                }
                if isUSD { row.usdCents = signed } else { row.cadCents = signed }
            } else {
                detailWords.append(word.text)
            }
        }
        row.dateText = dateWords.joined(separator: " ")
        row.details = detailWords.joined(separator: " ")
        return row
    }

    /// Whether a line's words all start in the Details column or further
    /// right, as a continuation line's do.
    func startsInDetailsColumn(_ line: TextLine) -> Bool {
        line.words.allSatisfy { $0.box.minX >= details.minX - details.height }
    }

    /// Whether a word is a lone minus sign just to the right of an amount.
    private static func isDetachedMinus(_ word: PositionedWord, after amount: PositionedWord) -> Bool {
        let sign = word.text.trimmingWhitespace
        guard sign == "-" || sign == "\u{2212}" else { return false }
        let gap = word.box.minX - amount.box.maxX
        return gap >= -1 && gap <= amount.box.height
    }

    /// Whether the number sits under the USD column (true) or the CAD one
    /// (false); nil if it is too far from either to belong to one.
    private func amountColumn(for box: WordBox) -> Bool? {
        var candidates = [(isUSD: false, distance: abs(cadRightEdge - box.maxX))]
        if let usdRightEdge { candidates.append((true, abs(usdRightEdge - box.maxX))) }
        guard let nearest = candidates.min(by: { $0.distance < $1.distance }),
              nearest.distance <= Self.maximumDistanceFromHeader else { return nil }
        return nearest.isUSD
    }

    private static let maximumDistanceFromHeader = 40.0
}
