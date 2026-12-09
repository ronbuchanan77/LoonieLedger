import Testing
import StatementReader

/// Statements recorded from real PDFs (anonymised), so the Reader sees the
/// positions a real text layer gives rather than hand-placed ones.
@Suite("Reading recorded Statements")
struct RecordedStatementTests {
    let reader = StatementReader()

    /// The smoke test's sample chequing PDF, recorded with
    /// `record-fixture sample-chequing-statement.pdf --redact "SAMPLE ONLY"`.
    @Test func readsTheRecordedSampleChequingStatement() throws {
        let statement = try reader.read(RecordedFixture.words("sample-chequing"))

        #expect(statement.account == ReadAccount(kind: .bank, name: "Basic Bank Account", lastFour: "0000"))
        #expect(statement.periodStart == CalendarDate(year: 2026, month: 2, day: 1))
        #expect(statement.periodEnd == CalendarDate(year: 2026, month: 2, day: 28))
        #expect(statement.transactions.map(\.date.iso) == ["2026-02-03", "2026-02-06", "2026-02-09", "2026-02-21"])
        #expect(statement.transactions.map(\.rawDescription) == [
            "POS Purchase LOBLAWS #0000",
            "POS Purchase SHOPPERS DRUG MART #0000",
            "Bill Payment ROGERS WIRELESS",
            "POS Purchase TIM HORTONS #0000",
        ])
        #expect(statement.transactions.map(\.amountCents) == [4567, 1230, 12005, 350])
    }
}
