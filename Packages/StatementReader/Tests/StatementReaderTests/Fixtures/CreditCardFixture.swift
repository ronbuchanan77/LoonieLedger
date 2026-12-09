import StatementReader

/// A simple, anonymised Scotia Visa Statement laid out like the real one: a
/// header block with the card's name, masked number and statement period,
/// then one or more transaction sections. Each section has a table under a
/// Ref. # / Trans. date / Post date / Details / Amount header; a USD section
/// has two amount columns, Amount (USD) and Amount (CAD).
struct CreditCardFixture {
    /// One table line. A row with no dates and no amounts is a continuation
    /// of the details above it. Credits are printed with a trailing minus.
    struct Row {
        var ref: String? = nil
        var transactionDate: String?
        var postDate: String? = nil
        var details: String
        var amount: String? = nil
        /// Only in a USD section.
        var usdAmount: String? = nil
        /// Prints the credit's minus as its own word just after the amount.
        var detachedMinus = false
    }

    struct Section {
        /// The heading printed above the table.
        var title: String
        var isUSD = false
        var rows: [Row]
    }

    var bankName = "Scotiabank"
    var cardName = "Scotia Momentum Visa Infinite card"
    var accountLabel = "Account number"
    var accountNumber = "4537 XXXX XXXX 1234"
    var period = "Statement period Nov 15, 2026 - Dec 14, 2026"
    var pages: [[Section]]

    init(rows: [Row]) { pages = [[Section(title: "Transactions since your last statement", rows: rows)]] }
    init(sections: [Section]) { pages = [sections] }
    init(pages: [[Section]]) { self.pages = pages }

    // Column positions (left edges of the header runs, right edges of numbers).
    let refX = 40.0
    let transactionDateX = 75.0
    let postDateX = 125.0
    let detailsX = 175.0
    let usdRight = 470.0
    let amountRight = 560.0

    var words: [PositionedWord] {
        var fixture = WordFixture()
        for (index, sections) in pages.enumerated() {
            let page = index + 1
            var y: Double
            if page == 1 {
                fixture.line(page: page, y: 40, (40, bankName))
                fixture.line(page: page, y: 60, (40, cardName))
                fixture.line(page: page, y: 75, (40, accountLabel), (130, accountNumber))
                fixture.line(page: page, y: 90, (40, period))
                fixture.line(page: page, y: 105, (40, "Previous balance"), (300, "1,234.56"))
                y = 140
            } else {
                y = 50
            }
            for section in sections {
                fixture.line(page: page, y: y, (40, section.title))
                y += 20
                if section.isUSD {
                    fixture.line(
                        page: page, y: y,
                        (refX, "REF.#"), (transactionDateX, "TRANS. DATE"), (postDateX, "POST DATE"),
                        (detailsX, "DETAILS"), (395, "AMOUNT (USD)"), (485, "AMOUNT (CAD)")
                    )
                } else {
                    fixture.line(
                        page: page, y: y,
                        (refX, "REF.#"), (transactionDateX, "TRANS. DATE"), (postDateX, "POST DATE"),
                        (detailsX, "DETAILS"), (500, "AMOUNT ($)")
                    )
                }
                y += 20
                for row in section.rows {
                    if let ref = row.ref { fixture.line(page: page, y: y, (refX, ref)) }
                    if let date = row.transactionDate { fixture.line(page: page, y: y, (transactionDateX, date)) }
                    if let date = row.postDate ?? row.transactionDate { fixture.line(page: page, y: y, (postDateX, date)) }
                    fixture.line(page: page, y: y, (detailsX, row.details))
                    if let amount = row.usdAmount { fixture.rightAligned(page: page, rightX: usdRight, y: y, amount) }
                    if let amount = row.amount { fixture.rightAligned(page: page, rightX: amountRight, y: y, amount) }
                    if row.detachedMinus { fixture.line(page: page, y: y, (amountRight + 2, "-")) }
                    y += 14
                }
                fixture.line(page: page, y: y + 4, (detailsX, "Total"))
                fixture.rightAligned(page: page, rightX: amountRight, y: y + 4, "999.99")
                y += 40
            }
            fixture.line(page: page, y: 760, (40, "Page \(page) of \(pages.count)"))
        }
        return fixture.words
    }
}
