/// The columns of a chequing transaction table, found from the x-positions of
/// its header words: Date, Transactions, Amounts withdrawn, Amounts deposited,
/// Balance.
struct ChequingColumns {
    enum AmountColumn: CaseIterable { case withdrawn, deposited, balance }

    let page: Int
    let headerY: Double
    let date: WordBox
    let description: WordBox
    let amountColumns: [(column: AmountColumn, box: WordBox)]

    /// Recognises a header line, or returns nil if the line isn't one.
    init?(header line: TextLine) {
        func word(_ matches: (String) -> Bool) -> WordBox? {
            line.words.first { matches($0.text.lowercased()) }?.box
        }
        guard let date = word({ $0 == "date" }),
              let description = word({ $0.hasPrefix("transaction") || $0.hasPrefix("description") }),
              let withdrawn = word({ $0.hasPrefix("withdraw") || $0.hasPrefix("debit") }),
              let balance = word({ $0.hasPrefix("balance") }) else { return nil }
        let deposited = word({ $0.hasPrefix("deposit") || $0.hasPrefix("credit") })

        self.page = line.page
        self.headerY = line.midY
        self.date = date
        self.description = description
        var amountColumns: [(AmountColumn, WordBox)] = [(.withdrawn, withdrawn), (.balance, balance)]
        if let deposited { amountColumns.append((.deposited, deposited)) }
        self.amountColumns = amountColumns
    }

    /// One table line split into its cells.
    struct Row {
        var dateText: String
        var description: String
        var amounts: [AmountColumn: Int]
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

    /// The amount column a number sits under: the header it overlaps or is
    /// nearest to, provided it is close enough to belong to one at all.
    private func amountColumn(for box: WordBox) -> AmountColumn? {
        let nearest = amountColumns
            .map { (column: $0.column, distance: Self.horizontalDistance($0.box, box)) }
            .min { $0.distance < $1.distance }
        guard let nearest, nearest.distance <= Self.maximumDistanceFromHeader else { return nil }
        return nearest.column
    }

    private static let maximumDistanceFromHeader = 40.0

    private static func horizontalDistance(_ a: WordBox, _ b: WordBox) -> Double {
        max(0, max(a.minX, b.minX) - min(a.maxX, b.maxX))
    }
}
