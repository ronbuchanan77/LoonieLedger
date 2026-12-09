import Testing
import StatementReader

@Suite("Reading a simple chequing Statement")
struct ChequingStatementTests {
    let reader = StatementReader()

    @Test func readsTheAccountAndStatementPeriod() throws {
        let fixture = ChequingFixture(rows: [
            .init(date: "Feb 1", description: "Opening Balance", balance: "1,500.00"),
            .init(date: "Feb 3", description: "POS Purchase LOBLAWS #1032", withdrawn: "45.67", balance: "1,454.33"),
        ])

        let statement = try reader.read(fixture.words)

        #expect(statement.account == ReadAccount(kind: .bank, name: "Basic Bank Account", lastFour: "2345"))
        #expect(statement.periodStart == CalendarDate(year: 2026, month: 2, day: 1))
        #expect(statement.periodEnd == CalendarDate(year: 2026, month: 2, day: 28))
        #expect(statement.statementMonth == StatementMonth(year: 2026, month: 2))
    }

    @Test func readsWithdrawalsAsPurchasesInCents() throws {
        let fixture = ChequingFixture(rows: [
            .init(date: "Feb 1", description: "Opening Balance", balance: "1,500.00"),
            .init(date: "Feb 3", description: "POS Purchase LOBLAWS #1032", withdrawn: "45.67", balance: "1,454.33"),
            .init(date: "Feb 9", description: "Bill Payment ROGERS", withdrawn: "1,210.05", balance: "244.28"),
            .init(date: "Feb 28", description: "Closing Balance", balance: "244.28"),
        ])

        let statement = try reader.read(fixture.words)

        #expect(statement.transactions == [
            ReadTransaction(
                date: CalendarDate(year: 2026, month: 2, day: 3),
                rawDescription: "POS Purchase LOBLAWS #1032",
                amountCents: 4567,
                kind: .purchase
            ),
            ReadTransaction(
                date: CalendarDate(year: 2026, month: 2, day: 9),
                rawDescription: "Bill Payment ROGERS",
                amountCents: 121005,
                kind: .purchase
            ),
        ])
    }

    @Test func dropsMoneyComingIn() throws {
        let fixture = ChequingFixture(rows: [
            .init(date: "Feb 5", description: "Payroll Deposit ACME CORP", deposited: "2,000.00", balance: "3,500.00"),
            .init(date: "Feb 6", description: "POS Purchase SHOPPERS DRUG MART", withdrawn: "12.30", balance: "3,487.70"),
        ])

        let statement = try reader.read(fixture.words)

        #expect(statement.transactions.map(\.rawDescription) == ["POS Purchase SHOPPERS DRUG MART"])
    }

    @Test func readsTransactionsOnEveryPage() throws {
        let fixture = ChequingFixture(pages: [
            [.init(date: "Feb 3", description: "POS Purchase LOBLAWS #1032", withdrawn: "45.67", balance: "1,454.33")],
            [.init(date: "Feb 20", description: "POS Purchase TIM HORTONS #22", withdrawn: "3.50", balance: "1,450.83")],
        ])

        let statement = try reader.read(fixture.words)

        #expect(statement.transactions.map(\.amountCents) == [4567, 350])
    }

    @Test func usesThePeriodToGiveEachDateItsYear() throws {
        var fixture = ChequingFixture(rows: [
            .init(date: "Dec 30", description: "POS Purchase LOBLAWS #1032", withdrawn: "45.67", balance: "1,454.33"),
            .init(date: "Jan 2", description: "POS Purchase TIM HORTONS #22", withdrawn: "3.50", balance: "1,450.83"),
        ])
        fixture.period = "Statement period Dec 15, 2025 to Jan 14, 2026"

        let statement = try reader.read(fixture.words)

        #expect(statement.transactions.map(\.date) == [
            CalendarDate(year: 2025, month: 12, day: 30),
            CalendarDate(year: 2026, month: 1, day: 2),
        ])
        #expect(statement.statementMonth == StatementMonth(year: 2026, month: 1))
    }
}

@Suite("Statements that cannot be read")
struct CouldNotBeReadTests {
    let reader = StatementReader()

    @Test func aPDFWithNoTextCannotBeRead() {
        #expect(throws: CouldNotBeRead.noText) { try reader.read([]) }
    }

    @Test func aPDFWhoseTextIsOnlyWhitespaceCannotBeRead() {
        let blank = PositionedWord(text: " ", page: 1, box: WordBox(x: 40, y: 40, width: 5, height: 10))

        #expect(throws: CouldNotBeRead.noText) { try reader.read([blank]) }
    }

    @Test func aStatementFromAnotherBankCannotBeRead() {
        var fixture = ChequingFixture(rows: [
            .init(date: "Feb 3", description: "POS Purchase LOBLAWS", withdrawn: "45.67", balance: "1,454.33"),
        ])
        fixture.bankName = "Some Other Bank"

        #expect(throws: CouldNotBeRead.notAScotiabankStatement) { try reader.read(fixture.words) }
    }

    @Test func aScotiabankDocumentWithNoTransactionTableCannotBeRead() {
        var fixture = WordFixture()
        fixture.line(y: 40, (40, "Scotiabank"))
        fixture.line(y: 60, (40, "Important changes to your account agreement"))

        #expect(throws: CouldNotBeRead.unrecognisedLayout) { try reader.read(fixture.words) }
    }

    @Test func aStatementWithNoPeriodCannotBeRead() {
        var fixture = ChequingFixture(rows: [])
        fixture.period = "Thank you for banking with us"

        #expect(throws: CouldNotBeRead.missingStatementPeriod) { try reader.read(fixture.words) }
    }
}
