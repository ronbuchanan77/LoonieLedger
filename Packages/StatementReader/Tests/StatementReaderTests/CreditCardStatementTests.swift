import Testing
import StatementReader

@Suite("Reading a Scotia Visa Statement")
struct CreditCardStatementTests {
    let reader = StatementReader()

    private func date(_ year: Int, _ month: Int, _ day: Int) -> CalendarDate {
        CalendarDate(year: year, month: month, day: day)
    }

    @Test func readsTheCardNameAndMaskedNumber() throws {
        let fixture = CreditCardFixture(rows: [
            .init(ref: "001", transactionDate: "Nov 16", details: "TIM HORTONS #1234 TORONTO ON", amount: "3.45"),
        ])

        let statement = try reader.read(fixture.words)

        #expect(statement.account == ReadAccount(
            kind: .creditCard, name: "Scotia Momentum Visa Infinite card", lastFour: "1234"
        ))
    }

    @Test func readsAnAmexStatementWhoseAccountNumberIsLabelledAccountHash() throws {
        var fixture = CreditCardFixture(rows: [
            .init(ref: "001", transactionDate: "Oct 14", postDate: "Oct 15", details: "DOMINOS PIZZA CARLETON PLACE ON", amount: "23.45"),
        ])
        fixture.bankName = "Scotiabank Gold"
        fixture.cardName = "American Express Card"
        fixture.accountLabel = "Account #"
        fixture.accountNumber = "3749 XXXXXX 91004"

        let statement = try reader.read(fixture.words)

        #expect(statement.account == ReadAccount(
            kind: .creditCard, name: "American Express Card", lastFour: "1004"
        ))
    }

    @Test func theStatementMonthIsTheMonthThePeriodEnds() throws {
        let fixture = CreditCardFixture(rows: [
            .init(transactionDate: "Nov 16", details: "TIM HORTONS #1234", amount: "3.45"),
        ])

        let statement = try reader.read(fixture.words)

        #expect(statement.periodStart == date(2026, 11, 15))
        #expect(statement.periodEnd == date(2026, 12, 14))
        #expect(statement.statementMonth == StatementMonth(year: 2026, month: 12))
    }

    @Test func aPeriodOverNewYearBelongsToJanuaryAndDatesGetTheirYear() throws {
        var fixture = CreditCardFixture(rows: [
            .init(transactionDate: "Dec 20", postDate: "Dec 21", details: "LCBO #217", amount: "54.10"),
            .init(transactionDate: "Jan 3", postDate: "Jan 4", details: "METRO #77", amount: "88.00"),
        ])
        fixture.period = "Statement period Dec 15 - Jan 14, 2027"

        let statement = try reader.read(fixture.words)

        #expect(statement.statementMonth == StatementMonth(year: 2027, month: 1))
        #expect(statement.transactions.map(\.date) == [date(2026, 12, 20), date(2027, 1, 3)])
    }

    @Test func readsPurchasesOnTheTransactionDate() throws {
        let fixture = CreditCardFixture(rows: [
            .init(ref: "001", transactionDate: "Nov 16", postDate: "Nov 18", details: "TIM HORTONS #1234 TORONTO ON", amount: "3.45"),
            .init(ref: "002", transactionDate: "Nov 20", postDate: "Nov 21", details: "LOBLAWS #1032 TORONTO ON", amount: "1,045.67"),
        ])

        let statement = try reader.read(fixture.words)

        #expect(statement.transactions == [
            ReadTransaction(date: date(2026, 11, 16), rawDescription: "TIM HORTONS #1234 TORONTO ON", amountCents: 345, kind: .purchase),
            ReadTransaction(date: date(2026, 11, 20), rawDescription: "LOBLAWS #1032 TORONTO ON", amountCents: 104567, kind: .purchase),
        ])
    }

    @Test func keepsMoneyComingInAndClassifiesItByDescription() throws {
        let fixture = CreditCardFixture(rows: [
            .init(transactionDate: "Nov 17", details: "PAYMENT FROM - *****12*3456", amount: "500.00-"),
            .init(transactionDate: "Nov 22", details: "MB-PAYMENT", amount: "200.00-"),
            .init(transactionDate: "Dec 1", details: "CASH BACK REWARD", amount: "24.18-"),
            .init(transactionDate: "Dec 3", details: "SPORT CHEK #512 TORONTO ON", amount: "79.99-"),
        ])

        let statement = try reader.read(fixture.words)

        #expect(statement.transactions.map(\.kind) == [.cardPayment, .cardPayment, .cashBack, .refund])
        #expect(statement.transactions.map(\.amountCents) == [-50000, -20000, -2418, -7999])
    }

    @Test func aMinusPrintedAsItsOwnWordAfterTheAmountMakesACredit() throws {
        var fixture = CreditCardFixture(rows: [
            .init(transactionDate: "Nov 11", details: "PAYMENT FROM - *****12*3456", amount: "4,945.99", detachedMinus: true),
            .init(transactionDate: "Nov 12", details: "CANADIAN TIRE #55", amount: "41.00"),
        ])

        let statement = try reader.read(fixture.words)

        #expect(statement.transactions.map(\.kind) == [.cardPayment, .purchase])
        #expect(statement.transactions.map(\.amountCents) == [-494_599, 4100])
    }

    @Test func foldsWrappedDetailsIntoOneDescription() throws {
        let fixture = CreditCardFixture(rows: [
            .init(transactionDate: "Nov 16", details: "AIR CANADA 0142345678901", amount: "612.30"),
            .init(transactionDate: nil, details: "TORONTO ON"),
            .init(transactionDate: "Nov 18", details: "UBER CANADA/UBERTRIP", amount: "18.40"),
        ])

        let statement = try reader.read(fixture.words)

        #expect(statement.transactions.map(\.rawDescription) == [
            "AIR CANADA 0142345678901 TORONTO ON",
            "UBER CANADA/UBERTRIP",
        ])
    }

    @Test func ignoresSectionTotals() throws {
        let fixture = CreditCardFixture(rows: [
            .init(transactionDate: "Nov 16", details: "TIM HORTONS #1234", amount: "3.45"),
        ])

        let statement = try reader.read(fixture.words)

        #expect(statement.transactions.map(\.amountCents) == [345])
    }

    @Test func convertsUSDSectionsUsingThePrintedCADAmount() throws {
        let fixture = CreditCardFixture(sections: [
            .init(title: "Transactions in Canadian dollars", rows: [
                .init(transactionDate: "Nov 16", details: "TIM HORTONS #1234", amount: "3.45"),
            ]),
            .init(title: "Transactions in U.S. dollars", isUSD: true, rows: [
                .init(transactionDate: "Nov 25", details: "AMAZON.COM SEATTLE WA", amount: "61.24", usdAmount: "45.00"),
                .init(transactionDate: "Nov 28", details: "AMAZON.COM SEATTLE WA", amount: "13.61-", usdAmount: "10.00-"),
            ]),
        ])

        let statement = try reader.read(fixture.words)

        #expect(statement.transactions == [
            ReadTransaction(date: date(2026, 11, 16), rawDescription: "TIM HORTONS #1234", amountCents: 345, kind: .purchase),
            ReadTransaction(
                date: date(2026, 11, 25), rawDescription: "AMAZON.COM SEATTLE WA", amountCents: 6124,
                originalAmount: OriginalAmount(cents: 4500, currency: "USD"), kind: .purchase
            ),
            ReadTransaction(
                date: date(2026, 11, 28), rawDescription: "AMAZON.COM SEATTLE WA", amountCents: -1361,
                originalAmount: OriginalAmount(cents: -1000, currency: "USD"), kind: .refund
            ),
        ])
    }

    @Test func readsSectionsOnEveryPage() throws {
        let fixture = CreditCardFixture(pages: [
            [.init(title: "Transactions since your last statement", rows: [
                .init(transactionDate: "Nov 16", details: "TIM HORTONS #1234", amount: "3.45"),
            ])],
            [.init(title: "Transactions in U.S. dollars", isUSD: true, rows: [
                .init(transactionDate: "Dec 2", details: "NETFLIX.COM LOS GATOS CA", amount: "21.77", usdAmount: "15.99"),
            ])],
        ])

        let statement = try reader.read(fixture.words)

        #expect(statement.transactions.map(\.rawDescription) == ["TIM HORTONS #1234", "NETFLIX.COM LOS GATOS CA"])
        #expect(statement.transactions.map(\.originalAmount) == [nil, OriginalAmount(cents: 1599, currency: "USD")])
    }

    @Test func aCardStatementWithoutAnAccountNumberCannotBeRead() {
        var fixture = CreditCardFixture(rows: [
            .init(transactionDate: "Nov 16", details: "TIM HORTONS #1234", amount: "3.45"),
        ])
        fixture.accountNumber = "XXXX XXXX"

        #expect(throws: CouldNotBeRead.missingAccountNumber) { try reader.read(fixture.words) }
    }
}
