/// A Scotiabank Bank Account (chequing or savings) Statement.
///
/// Header block: the Account's product name, "Account number …" and the
/// statement period ("… Feb 1, 2026 to Feb 28, 2026"). Then, on each page, a
/// table under a Date / Transactions / Amounts withdrawn / Amounts deposited /
/// Balance header. Withdrawals are purchases; money coming in is dropped, and
/// the Balance column is only recognised so it isn't mistaken for an amount
/// (balances are never read, ADR 0001).
///
/// The table's quirks: a date is printed only on the first transaction of a
/// day, and a long description wraps onto continuation lines with no date
/// and no amount.
enum ChequingLayout: StatementLayout {
    static func recognises(_ text: StatementText) -> Bool {
        text.lines.indices.contains { ChequingColumns.header(in: text.lines, at: $0) != nil }
    }

    static func read(_ text: StatementText) throws(CouldNotBeRead) -> ReadStatement {
        guard let period = text.statementPeriod else { throw .missingStatementPeriod }
        guard let lastFour = accountLastFour(text) else { throw .missingAccountNumber }

        let lines = text.lines
        var entries = TableEntries(periodStart: period.start, periodEnd: period.end)
        var columns: ChequingColumns?
        var index = 0
        while index < lines.count {
            if let header = ChequingColumns.header(in: lines, at: index) {
                columns = header.columns
                entries.finishEntry()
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
            account: ReadAccount(kind: .bank, name: accountName(text), lastFour: lastFour),
            periodStart: period.start,
            periodEnd: period.end,
            transactions: entries.transactions
        )
    }

    /// The last four digits on the "Account number" line.
    private static func accountLastFour(_ text: StatementText) -> String? {
        for line in text.lines {
            let lowered = line.text.lowercased()
            guard let range = lowered.firstRange(of: "account number") ?? lowered.firstRange(of: "account no") else { continue }
            let digits = lowered[range.upperBound...].filter(\.isASCIIDigit)
            if digits.count >= 4 { return String(digits.suffix(4)) }
        }
        return nil
    }

    /// The product name printed above the account number, e.g. "Basic Bank Account".
    private static func accountName(_ text: StatementText) -> String {
        let productWords = ["account", "package", "chequing", "savings"]
        let name = text.lines.first { line in
            let lowered = line.text.lowercased()
            return productWords.contains { lowered.contains($0) }
                && !lowered.contains("number") && !lowered.contains("scotiabank")
        }
        return name?.text ?? "Scotiabank Bank Account"
    }
}

/// Turns table rows into transactions, top to bottom across every page.
///
/// A row with a date or an amount starts an entry; a dated row with no amount
/// (such as "Opening Balance") starts one too, so its continuation lines stay
/// with it. A row with no date and no amount, just below the entry and in the
/// description column, is a continuation line. Anything else ends the entry.
/// An entry becomes a purchase only if it has an amount withdrawn.
private struct TableEntries {
    let periodStart: CalendarDate
    let periodEnd: CalendarDate
    private(set) var transactions: [ReadTransaction] = []

    /// The last date printed; rows without one carry it forward.
    private var date: CalendarDate?
    private var entry: Entry?

    private struct Entry {
        var date: CalendarDate?
        var description: [String]
        var withdrawn: Int?
        var lastLine: TextLine
    }

    init(periodStart: CalendarDate, periodEnd: CalendarDate) {
        self.periodStart = periodStart
        self.periodEnd = periodEnd
    }

    mutating func add(_ row: ChequingColumns.Row, line: TextLine, columns: ChequingColumns) {
        if !row.dateText.isEmpty {
            // Text in the date column that isn't a date isn't a table row.
            guard let (month, day) = DateText.monthDay(row.dateText) else { return finishEntry() }
            date = DateText.date(month: month, day: day, within: periodStart, periodEnd)
            startEntry(row, line: line)
        } else if row.hasAmount {
            startEntry(row, line: line)
        } else if row.amounts.isEmpty, !row.description.isEmpty, let open = entry,
                  isContinuation(line, of: open, columns: columns) {
            entry?.description.append(row.description)
            entry?.lastLine = line
        } else {
            finishEntry()
        }
    }

    mutating func finishEntry() {
        defer { entry = nil }
        guard let entry, let date = entry.date, let withdrawn = entry.withdrawn else { return }
        transactions.append(ReadTransaction(
            date: date,
            rawDescription: entry.description.joined(separator: " "),
            amountCents: withdrawn,
            kind: .purchase
        ))
    }

    private mutating func startEntry(_ row: ChequingColumns.Row, line: TextLine) {
        finishEntry()
        let description = row.description.isEmpty ? [] : [row.description]
        entry = Entry(date: date, description: description, withdrawn: row.amounts[.withdrawn], lastLine: line)
    }

    private func isContinuation(_ line: TextLine, of entry: Entry, columns: ChequingColumns) -> Bool {
        line.page == entry.lastLine.page
            && line.midY - entry.lastLine.midY <= entry.lastLine.height * 2
            && columns.startsInDescriptionColumn(line)
    }
}
