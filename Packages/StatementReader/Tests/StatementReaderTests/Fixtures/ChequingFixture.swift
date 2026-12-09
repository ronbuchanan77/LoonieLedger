import StatementReader

/// A simple, anonymised Scotiabank chequing Statement laid out like the real
/// one: a header block, then a table with Date, Transactions, Amounts
/// withdrawn, Amounts deposited and Balance columns.
struct ChequingFixture {
    struct Row {
        var date: String?
        var description: String
        var withdrawn: String? = nil
        var deposited: String? = nil
        var balance: String? = nil
    }

    var bankName = "Scotiabank"
    var accountName = "Basic Bank Account"
    var accountNumber = "12345 00123 45"
    var period = "Statement period Feb 1, 2026 to Feb 28, 2026"
    var pages: [[Row]]

    init(rows: [Row]) { pages = [rows] }
    init(pages: [[Row]]) { self.pages = pages }

    // Column positions (left edges of the header runs, right edges of numbers).
    static let dateX = 40.0
    static let descriptionX = 90.0
    static let withdrawnRight = 405.0
    static let depositedRight = 520.0
    static let balanceRight = 585.0

    var words: [PositionedWord] {
        var fixture = WordFixture()
        for (index, rows) in pages.enumerated() {
            let page = index + 1
            if page == 1 {
                fixture.line(page: page, y: 40, (40, bankName))
                fixture.line(page: page, y: 60, (40, accountName))
                fixture.line(page: page, y: 75, (40, "Account number"), (130, accountNumber))
                fixture.line(page: page, y: 90, (40, period))
            }
            let headerY = page == 1 ? 130.0 : 50.0
            fixture.line(
                page: page, y: headerY,
                (Self.dateX, "Date"),
                (Self.descriptionX, "Transactions"),
                (300, "Amounts withdrawn ($)"),
                (415, "Amounts deposited ($)"),
                (530, "Balance ($)")
            )
            var y = headerY + 20
            for row in rows {
                if let date = row.date { fixture.line(page: page, y: y, (Self.dateX, date)) }
                fixture.line(page: page, y: y, (Self.descriptionX, row.description))
                if let amount = row.withdrawn { fixture.rightAligned(page: page, rightX: Self.withdrawnRight, y: y, amount) }
                if let amount = row.deposited { fixture.rightAligned(page: page, rightX: Self.depositedRight, y: y, amount) }
                if let amount = row.balance { fixture.rightAligned(page: page, rightX: Self.balanceRight, y: y, amount) }
                y += 14
            }
            fixture.line(page: page, y: 760, (40, "Page \(page) of \(pages.count)"))
        }
        return fixture.words
    }
}
