/// The columns of a chequing transaction table, found from the x-positions of
/// its header words: Date, Transactions, Amounts withdrawn, Amounts deposited,
/// Balance.
///
/// The header may sit on one line or wrap over two or three close lines
/// ("Amounts" above "withdrawn ($)"). Amounts are right-aligned under their
/// headers, so each number goes to the amount column whose right edge is
/// nearest its own; that keeps a wide Balance from being read as a deposit.
struct ChequingColumns {
    enum AmountColumn: CaseIterable { case withdrawn, deposited, balance }

    let page: Int
    /// The bottom edge of the header; the table's rows sit below it.
    let headerBottom: Double
    let description: WordBox
    /// Each amount column and the x its numbers are right-aligned to.
    let amountColumns: [(column: AmountColumn, rightEdge: Double)]

    /// Recognises a table header starting at `lines[index]`, and says how
    /// many lines it takes up. Nil if no header starts there.
    static func header(in lines: [TextLine], at index: Int) -> (columns: ChequingColumns, lineCount: Int)? {
        guard lines[index].words.contains(where: { isHeaderWord($0.text) }) else { return nil }
        var band: [TextLine] = []
        for line in lines[index...].prefix(maximumHeaderLines) {
            if let last = band.last {
                guard line.page == last.page, line.midY - last.midY <= last.height * 1.5 else { break }
            }
            band.append(line)
            if let columns = ChequingColumns(band: band) { return (columns, band.count) }
        }
        return nil
    }

    private static let maximumHeaderLines = 3

    private init?(band: [TextLine]) {
        let words = band.flatMap(\.words)
        func word(_ matches: (String) -> Bool) -> PositionedWord? {
            words.first { matches($0.text.lowercased()) }
        }
        guard let date = word({ $0 == "date" }),
              let description = word({ $0.hasPrefix("transaction") || $0.hasPrefix("description") }),
              let withdrawn = word({ $0.hasPrefix("withdraw") || $0.hasPrefix("debit") }),
              let balance = word({ $0.hasPrefix("balance") }),
              date.box.maxX < description.box.minX else { return nil }
        let deposited = word({ $0.hasPrefix("deposit") || $0.hasPrefix("credit") })

        func rightEdge(of keyword: PositionedWord) -> Double {
            // A unit marker such as "($)" right after the keyword ends the header.
            let marker = words.first { word in
                word.text.hasPrefix("(") && abs(word.box.midY - keyword.box.midY) < keyword.box.height / 2
                    && word.box.minX >= keyword.box.maxX && word.box.minX - keyword.box.maxX <= keyword.box.height
            }
            return marker?.box.maxX ?? keyword.box.maxX
        }

        self.page = band[0].page
        self.headerBottom = words.map(\.box.maxY).max() ?? band[0].midY
        self.description = description.box
        var amountColumns: [(AmountColumn, Double)] = [
            (.withdrawn, rightEdge(of: withdrawn)),
            (.balance, rightEdge(of: balance)),
        ]
        if let deposited { amountColumns.append((.deposited, rightEdge(of: deposited))) }
        self.amountColumns = amountColumns
    }

    private static func isHeaderWord(_ text: String) -> Bool {
        let lowered = text.lowercased()
        return ["date", "transaction", "description", "amount", "withdraw", "deposit", "debit", "credit", "balance"]
            .contains { lowered.hasPrefix($0) }
    }

    /// Whether a line sits in this table: same page, below the header.
    func contains(_ line: TextLine) -> Bool {
        line.page == page && line.midY > headerBottom
    }

    /// One table line split into its cells.
    struct Row {
        var dateText: String
        var description: String
        var amounts: [AmountColumn: Int]

        /// Withdrawn or deposited; a Balance alone doesn't count.
        var hasAmount: Bool { amounts[.withdrawn] != nil || amounts[.deposited] != nil }
    }

    func row(_ line: TextLine) -> Row {
        var dateWords: [String] = []
        var descriptionWords: [String] = []
        var amounts: [AmountColumn: Int] = [:]

        for word in line.words {
            if word.box.maxX < description.minX {
                dateWords.append(word.text)
            } else if let cents = MoneyText.cents(word.text), let column = amountColumn(for: word.box) {
                amounts[column] = cents
            } else {
                descriptionWords.append(word.text)
            }
        }
        return Row(
            dateText: dateWords.joined(separator: " "),
            description: descriptionWords.joined(separator: " "),
            amounts: amounts
        )
    }

    /// Whether a line's words all start in the description column or further
    /// right, as a continuation line's do.
    func startsInDescriptionColumn(_ line: TextLine) -> Bool {
        line.words.allSatisfy { $0.box.minX >= description.minX - description.height }
    }

    /// The amount column whose right edge is nearest the number's, provided
    /// it is close enough to belong to one at all.
    private func amountColumn(for box: WordBox) -> AmountColumn? {
        let nearest = amountColumns
            .map { (column: $0.column, distance: abs($0.rightEdge - box.maxX)) }
            .min { $0.distance < $1.distance }
        guard let nearest, nearest.distance <= Self.maximumDistanceFromHeader else { return nil }
        return nearest.column
    }

    private static let maximumDistanceFromHeader = 40.0
}
