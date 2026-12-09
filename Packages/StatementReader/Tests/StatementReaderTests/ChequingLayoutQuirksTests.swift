import Testing
import StatementReader

/// The quirks of real Scotiabank chequing and savings Statements.
@Suite("Reading the quirks of a Bank Account Statement")
struct ChequingLayoutQuirksTests {
    let reader = StatementReader()

    // MARK: Carry-forward dates

    @Test func aDatePrintedOnTheFirstTransactionOfADayCarriesForward() throws {
        let fixture = ChequingFixture(rows: [
            .init(date: "Feb 3", description: "POS Purchase LOBLAWS #1032", withdrawn: "45.67", balance: "1,454.33"),
            .init(date: nil, description: "POS Purchase TIM HORTONS #22", withdrawn: "3.50", balance: "1,450.83"),
            .init(date: nil, description: "Bill Payment ROGERS", withdrawn: "20.00", balance: "1,430.83"),
            .init(date: "Feb 9", description: "POS Purchase SHOPPERS DRUG MART", withdrawn: "12.30", balance: "1,418.53"),
            .init(date: nil, description: "POS Purchase METRO #7", withdrawn: "8.00", balance: "1,410.53"),
        ])

        let statement = try reader.read(fixture.words)

        #expect(statement.transactions.map(\.date.iso) == [
            "2026-02-03", "2026-02-03", "2026-02-03", "2026-02-09", "2026-02-09",
        ])
        #expect(statement.transactions.map(\.amountCents) == [4567, 350, 2000, 1230, 800])
    }

    @Test func aDateCarriesForwardOntoTheNextPage() throws {
        let fixture = ChequingFixture(pages: [
            [.init(date: "Feb 12", description: "POS Purchase LOBLAWS #1032", withdrawn: "45.67", balance: "1,454.33")],
            [.init(date: nil, description: "POS Purchase TIM HORTONS #22", withdrawn: "3.50", balance: "1,450.83")],
        ])

        let statement = try reader.read(fixture.words)

        #expect(statement.transactions.map(\.date.iso) == ["2026-02-12", "2026-02-12"])
    }

    // MARK: Years from the statement period

    @Test func aStatementRunningFromDecemberIntoJanuaryGivesEachDateItsOwnYear() throws {
        var fixture = ChequingFixture(rows: [
            .init(date: "Dec 2", description: "POS Purchase LOBLAWS #1032", withdrawn: "45.67", balance: "1,454.33"),
            .init(date: "Dec 31", description: "POS Purchase LCBO #12", withdrawn: "30.00", balance: "1,424.33"),
            .init(date: nil, description: "POS Purchase TIM HORTONS #22", withdrawn: "3.50", balance: "1,420.83"),
            .init(date: "Jan 1", description: "POS Purchase METRO #7", withdrawn: "8.00", balance: "1,412.83"),
        ])
        fixture.period = "Statement period Dec 2, 2025 to Jan 1, 2026"

        let statement = try reader.read(fixture.words)

        #expect(statement.transactions.map(\.date.iso) == [
            "2025-12-02", "2025-12-31", "2025-12-31", "2026-01-01",
        ])
        #expect(statement.statementMonth == StatementMonth(year: 2026, month: 1))
    }

    @Test func aDateJustBeforeThePeriodTakesTheYearThatKeepsItClosest() throws {
        var fixture = ChequingFixture(rows: [
            .init(date: "Dec 31", description: "POS Purchase LCBO #12", withdrawn: "30.00", balance: "1,424.33"),
            .init(date: "Jan 5", description: "POS Purchase METRO #7", withdrawn: "8.00", balance: "1,416.33"),
        ])
        fixture.period = "Statement period Jan 2, 2026 to Feb 1, 2026"

        let statement = try reader.read(fixture.words)

        #expect(statement.transactions.map(\.date.iso) == ["2025-12-31", "2026-01-05"])
    }

    @Test func aPeriodWhoseStartDateHasNoYearTakesItFromTheEndDate() throws {
        var fixture = ChequingFixture(rows: [
            .init(date: "Dec 20", description: "POS Purchase LCBO #12", withdrawn: "30.00", balance: "1,424.33"),
            .init(date: "Jan 5", description: "POS Purchase METRO #7", withdrawn: "8.00", balance: "1,416.33"),
        ])
        fixture.period = "Statement period Dec 15 to Jan 14, 2026"

        let statement = try reader.read(fixture.words)

        #expect(statement.periodStart == CalendarDate(year: 2025, month: 12, day: 15))
        #expect(statement.periodEnd == CalendarDate(year: 2026, month: 1, day: 14))
        #expect(statement.transactions.map(\.date.iso) == ["2025-12-20", "2026-01-05"])
    }

    // MARK: Continuation lines

    @Test func continuationLinesFoldIntoTheRawDescription() throws {
        let fixture = ChequingFixture(rows: [
            .init(date: "Feb 3", description: "Point of sale purchase", withdrawn: "45.67", balance: "1,454.33"),
            .init(date: nil, description: "LOBLAWS #1032"),
            .init(date: nil, description: "TORONTO ON"),
            .init(date: nil, description: "Bill payment", withdrawn: "20.00", balance: "1,434.33"),
            .init(date: nil, description: "ROGERS WIRELESS"),
            .init(date: "Feb 4", description: "Service charge", withdrawn: "4.00", balance: "1,430.33"),
        ])

        let statement = try reader.read(fixture.words)

        #expect(statement.transactions.map(\.rawDescription) == [
            "Point of sale purchase LOBLAWS #1032 TORONTO ON",
            "Bill payment ROGERS WIRELESS",
            "Service charge",
        ])
        #expect(statement.transactions.map(\.amountCents) == [4567, 2000, 400])
    }

    @Test func aContinuationOfMoneyComingInIsDroppedWithIt() throws {
        let fixture = ChequingFixture(rows: [
            .init(date: "Feb 3", description: "Point of sale purchase", withdrawn: "45.67", balance: "1,454.33"),
            .init(date: nil, description: "LOBLAWS #1032"),
            .init(date: "Feb 5", description: "Payroll deposit", deposited: "2,000.00", balance: "3,454.33"),
            .init(date: nil, description: "ACME CORP"),
            .init(date: "Feb 6", description: "Opening note for a closed account"),
            .init(date: nil, description: "SEE BRANCH"),
        ])

        let statement = try reader.read(fixture.words)

        #expect(statement.transactions.map(\.rawDescription) == ["Point of sale purchase LOBLAWS #1032"])
    }

    @Test func textBelowTheTableIsNotAContinuation() throws {
        var fixture = WordFixture()
        fixture.line(y: 40, (40, "Scotiabank"))
        fixture.line(y: 60, (40, "Basic Bank Account"))
        fixture.line(y: 75, (40, "Account number"), (130, "12345 00123 45"))
        fixture.line(y: 90, (40, "Statement period Feb 1, 2026 to Feb 28, 2026"))
        fixture.line(y: 130, (40, "Date"), (90, "Transactions"), (300, "Amounts withdrawn ($)"), (415, "Amounts deposited ($)"), (530, "Balance ($)"))
        fixture.line(y: 150, (40, "Feb 3"), (90, "Point of sale purchase"))
        fixture.rightAligned(rightX: 405, y: 150, "45.67")
        fixture.rightAligned(rightX: 585, y: 150, "1,454.33")
        fixture.line(y: 164, (90, "LOBLAWS #1032"))
        fixture.line(y: 400, (90, "Thank you for banking with Scotiabank"))
        fixture.line(y: 760, (40, "Page 1 of 1"))

        let statement = try reader.read(fixture.words)

        #expect(statement.transactions.map(\.rawDescription) == ["Point of sale purchase LOBLAWS #1032"])
    }

    // MARK: Columns and balances

    @Test func numbersInAWideBalanceColumnAreNeverAmounts() throws {
        var fixture = ChequingFixture(rows: [
            .init(date: "Feb 1", description: "Opening Balance", balance: "1,234,567.89"),
            .init(date: "Feb 3", description: "POS Purchase LOBLAWS #1032", withdrawn: "45.67", balance: "1,234,522.22"),
            .init(date: nil, description: "Interest paid", deposited: "0.12", balance: "1,234,522.34"),
            .init(date: "Feb 4", description: "Overdraft note", balance: "12.30-"),
            .init(date: "Feb 28", description: "Closing Balance", balance: "1,234,522.34"),
        ])
        fixture.balanceHeaderX = 560
        fixture.balanceRight = 615

        let statement = try reader.read(fixture.words)

        #expect(statement.transactions == [
            ReadTransaction(
                date: CalendarDate(year: 2026, month: 2, day: 3),
                rawDescription: "POS Purchase LOBLAWS #1032",
                amountCents: 4567,
                kind: .purchase
            ),
        ])
    }

    @Test func amountHeadersPrintedOnTwoLinesStillGiveTheColumns() throws {
        var fixture = ChequingFixture(rows: [
            .init(date: "Feb 3", description: "POS Purchase LOBLAWS #1032", withdrawn: "45.67", balance: "1,454.33"),
            .init(date: "Feb 5", description: "Payroll Deposit ACME CORP", deposited: "2,000.00", balance: "3,454.33"),
        ])
        fixture.twoLineHeader = true

        let statement = try reader.read(fixture.words)

        #expect(statement.transactions.map(\.rawDescription) == ["POS Purchase LOBLAWS #1032"])
        #expect(statement.transactions.map(\.amountCents) == [4567])
    }

    // MARK: Money coming in

    @Test func payInterestAndETransfersReceivedAreDropped() throws {
        let fixture = ChequingFixture(rows: [
            .init(date: "Feb 3", description: "POS Purchase LOBLAWS #1032", withdrawn: "45.67", balance: "1,454.33"),
            .init(date: nil, description: "Interest paid", deposited: "0.12", balance: "1,454.45"),
            .init(date: "Feb 10", description: "e-Transfer received", deposited: "50.00", balance: "1,504.45"),
            .init(date: nil, description: "JANE DOE"),
            .init(date: nil, description: "Payroll deposit ACME CORP", deposited: "2,000.00", balance: "3,504.45"),
            .init(date: nil, description: "e-Transfer sent", withdrawn: "25.00", balance: "3,479.45"),
            .init(date: nil, description: "JOHN DOE"),
        ])

        let statement = try reader.read(fixture.words)

        #expect(statement.transactions.map(\.rawDescription) == [
            "POS Purchase LOBLAWS #1032",
            "e-Transfer sent JOHN DOE",
        ])
        #expect(statement.transactions.map(\.date.iso) == ["2026-02-03", "2026-02-10"])
        #expect(statement.transactions.allSatisfy { $0.amountCents > 0 && $0.kind == .purchase })
    }
}
