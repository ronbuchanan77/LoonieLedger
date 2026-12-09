import GRDB
import StatementReader

/// One row of the Transactions list.
public struct TransactionListItem: Identifiable, Hashable, Sendable {
    public var id: String
    public var date: CalendarDate
    public var rawDescription: String
    /// Signed CAD cents: positive is money going out.
    public var amountCents: Int
    /// The amount as printed in another currency (USD), when it was converted.
    public var originalAmount: OriginalAmount?
    public var kind: TransactionKind
    public var accountName: String
    public var accountLastFour: String
}

extension LoonieTracker {
    /// Every transaction, newest first. Transactions on the same day are
    /// listed in reverse of the order the Statement printed them.
    public func transactions() throws -> [TransactionListItem] {
        try database.read { db in
            try Row.fetchAll(db, sql: """
                SELECT t.id, t.txn_date, t.raw_description, t.amount_cents, t.kind,
                       t.original_amount_cents, t.original_currency,
                       a.name AS account_name, a.last_four
                FROM transactions t
                JOIN accounts a ON a.id = t.account_id
                JOIN statements s ON s.id = t.statement_id
                ORDER BY t.txn_date DESC, s.imported_at DESC, s.id, t.statement_position DESC
                """
            ).map { row in
                TransactionListItem(
                    id: row["id"],
                    date: CalendarDate(iso: row["txn_date"])!,
                    rawDescription: row["raw_description"],
                    amountCents: row["amount_cents"],
                    originalAmount: Self.originalAmount(cents: row["original_amount_cents"], currency: row["original_currency"]),
                    kind: TransactionKind(rawValue: row["kind"]) ?? .purchase,
                    accountName: row["account_name"],
                    accountLastFour: row["last_four"]
                )
            }
        }
    }

    private static func originalAmount(cents: Int?, currency: String?) -> OriginalAmount? {
        guard let cents, let currency else { return nil }
        return OriginalAmount(cents: cents, currency: currency)
    }
}
