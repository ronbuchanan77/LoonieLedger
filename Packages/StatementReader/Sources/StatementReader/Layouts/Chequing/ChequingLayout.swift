/// A Scotiabank Bank Account (chequing or savings) Statement.
///
/// Header block: the Account's product name, "Account number …" and the
/// statement period ("… Feb 1, 2026 to Feb 28, 2026"). Then, on each page, a
/// table under a Date / Transactions / Amounts withdrawn / Amounts deposited /
/// Balance header. Withdrawals are purchases; money coming in is dropped, and
/// the Balance column is only recognised so it isn't mistaken for an amount.
enum ChequingLayout: StatementLayout {
    static func recognises(_ text: StatementText) -> Bool {
        text.lines.contains { ChequingColumns(header: $0) != nil }
    }

    static func read(_ text: StatementText) throws(CouldNotBeRead) -> ReadStatement {
        guard let period = text.statementPeriod else { throw .missingStatementPeriod }
        guard let lastFour = accountLastFour(text) else { throw .missingAccountNumber }

        var transactions: [ReadTransaction] = []
        var columns: ChequingColumns?
        for line in text.lines {
            if let header = ChequingColumns(header: line) {
                columns = header
                continue
            }
            guard let columns, columns.page == line.page, line.midY > columns.headerY else { continue }

            let row = columns.row(line)
            guard let (month, day) = DateText.monthDay(row.dateText),
                  let withdrawn = row.amounts[.withdrawn] else { continue }
            transactions.append(ReadTransaction(
                date: DateText.date(month: month, day: day, within: period.start, period.end),
                rawDescription: row.description,
                amountCents: withdrawn,
                kind: .purchase
            ))
        }

        return ReadStatement(
            account: ReadAccount(kind: .bank, name: accountName(text), lastFour: lastFour),
            periodStart: period.start,
            periodEnd: period.end,
            transactions: transactions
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
                && ChequingColumns(header: line) == nil
        }
        return name?.text ?? "Scotiabank Bank Account"
    }
}
