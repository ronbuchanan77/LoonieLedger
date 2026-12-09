/// A Scotiabank Credit Card (Scotia Visa) Statement.
///
/// Header block: the card's name ("Scotia Momentum Visa Infinite card"),
/// "Account number" with the number masked ("4537 XXXX XXXX 1234") and the
/// statement period ("Nov 15, 2026 - Dec 14, 2026", or "Dec 15 - Jan 14, 2027").
/// Then one or more sections, each a table under a Ref. # / Trans. date /
/// Post date / Details / Amount header (see `CreditCardColumns`).
///
/// Every row prints its own dates; the transaction date is the one kept. A
/// long description wraps onto continuation lines with no date and no amount.
/// Rows with an amount but no date (section totals) are not transactions.
/// Credits are printed with a minus and are kept, classified by description
/// (see `CardCredit`). In a U.S. dollar section the CAD amount printed is the
/// amount, and the USD amount is kept as the original.
enum CreditCardLayout: StatementLayout {
    static func recognises(_ text: StatementText) -> Bool {
        text.lines.indices.contains { CreditCardColumns.header(in: text.lines, at: $0) != nil }
    }

    static func read(_ text: StatementText) throws(CouldNotBeRead) -> ReadStatement {
        guard let period = text.statementPeriod else { throw .missingStatementPeriod }
        guard let lastFour = text.accountLastFour else { throw .missingAccountNumber }

        let lines = text.lines
        var entries = CardEntries(periodStart: period.start, periodEnd: period.end)
        var columns: CreditCardColumns?
        var index = 0
        while index < lines.count {
            if let header = CreditCardColumns.header(in: lines, at: index) {
                entries.finishEntry()
                columns = header.columns
                index += header.lineCount
                continue
            }
            let line = lines[index]
            index += 1
            if let columns, columns.contains(line) {
                entries.add(columns.row(line), line: line, columns: columns)
            } else {
                entries.finishEntry()
            }
        }
        entries.finishEntry()

        return ReadStatement(
            account: ReadAccount(kind: .creditCard, name: cardName(text), lastFour: lastFour),
            periodStart: period.start,
            periodEnd: period.end,
            transactions: entries.transactions
        )
    }

    /// The card's product name, e.g. "Scotia Momentum Visa Infinite card" or
    /// "American Express Card".
    private static func cardName(_ text: StatementText) -> String {
        let name = text.lines.first { line in
            let lowered = line.text.lowercased()
            let isCardName = lowered.contains("visa") || lowered.contains("american express")
            return isCardName && !lowered.contains("number") && !lowered.contains(where: \.isASCIIDigit)
        }
        return name?.text ?? "Scotiabank Credit Card"
    }
}

/// What money coming in on a card is, from its description.
enum CardCredit {
    static func kind(of description: String) -> TransactionKind {
        let upper = description.uppercased()
        if upper.contains("CASH BACK") || upper.contains("CASHBACK") { return .cashBack }
        if upper.contains("PAYMENT") { return .cardPayment }
        return .refund
    }
}

/// Turns card table rows into transactions, top to bottom across every page.
private struct CardEntries {
    let periodStart: CalendarDate
    let periodEnd: CalendarDate
    private(set) var transactions: [ReadTransaction] = []
    private var entry: Entry?

    private struct Entry {
        var date: CalendarDate
        var description: [String]
        var cadCents: Int?
        var usdCents: Int?
        var lastLine: TextLine
    }

    init(periodStart: CalendarDate, periodEnd: CalendarDate) {
        self.periodStart = periodStart
        self.periodEnd = periodEnd
    }

    mutating func add(_ row: CreditCardColumns.Row, line: TextLine, columns: CreditCardColumns) {
        if !row.dateText.isEmpty {
            finishEntry()
            // Text left of Details that holds no date isn't a transaction row.
            guard let (month, day) = DateText.firstMonthDay(in: row.dateText) else { return }
            entry = Entry(
                date: DateText.date(month: month, day: day, within: periodStart, periodEnd),
                description: row.details.isEmpty ? [] : [row.details],
                cadCents: row.cadCents,
                usdCents: row.usdCents,
                lastLine: line
            )
        } else if row.cadCents == nil, row.usdCents == nil, !row.details.isEmpty, let open = entry,
                  line.page == open.lastLine.page,
                  line.midY - open.lastLine.midY <= open.lastLine.height * 2,
                  columns.startsInDetailsColumn(line) {
            entry?.description.append(row.details)
            entry?.lastLine = line
        } else {
            finishEntry()
        }
    }

    mutating func finishEntry() {
        defer { entry = nil }
        guard let entry, let cents = entry.cadCents else { return }
        let description = entry.description.joined(separator: " ")
        transactions.append(ReadTransaction(
            date: entry.date,
            rawDescription: description,
            amountCents: cents,
            originalAmount: entry.usdCents.map { OriginalAmount(cents: $0, currency: "USD") },
            kind: cents < 0 ? CardCredit.kind(of: description) : .purchase
        ))
    }
}
