import GRDB
import StatementReader

/// One row of the Transactions list.
public struct TransactionListItem: Identifiable, Hashable, Sendable {
    public var id: String
    public var date: CalendarDate
    public var rawDescription: String
    /// Signed CAD cents: positive is money going out.
    public var amountCents: Int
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
                    kind: TransactionKind(rawValue: row["kind"]) ?? .purchase,
                    accountName: row["account_name"],
                    accountLastFour: row["last_four"]
                )
            }
        }
    }
}
