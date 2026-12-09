import Foundation
import GRDB
import StatementReader

/// The file a Statement was read from.
public struct StatementFile: Hashable, Sendable {
    public var name: String
    /// SHA-256 of the file's bytes, hex-encoded.
    public var contentHash: String

    public init(name: String, contentHash: String) {
        self.name = name
        self.contentHash = contentHash
    }
}

/// What importing one Statement added.
public struct ImportedStatement: Hashable, Sendable {
    public var statementID: String
    public var account: Account
    public var periodStart: CalendarDate
    public var periodEnd: CalendarDate
    public var statementMonth: StatementMonth
    public var transactionsAdded: Int
}

extension LoonieTracker {
    /// Stores a read Statement: its Account (created the first time it's
    /// seen), the Statement and its transactions.
    @discardableResult
    public func importStatement(_ statement: ReadStatement, from file: StatementFile) throws -> ImportedStatement {
        try database.write { db in
            let account = try Self.findOrCreateAccount(statement.account, in: db)
            let statementID = UUID().uuidString
            try db.execute(
                sql: """
                    INSERT INTO statements (id, account_id, file_name, file_hash, period_start, period_end, statement_month)
                    VALUES (?, ?, ?, ?, ?, ?, ?)
                    """,
                arguments: [statementID, account.id, file.name, file.contentHash,
                            statement.periodStart.iso, statement.periodEnd.iso, statement.statementMonth.iso]
            )
            for (position, transaction) in statement.transactions.enumerated() {
                try db.execute(
                    sql: """
                        INSERT INTO transactions (id, account_id, statement_id, statement_position, txn_date,
                            raw_description, kind, amount_cents, original_amount_cents, original_currency)
                        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                        """,
                    arguments: [UUID().uuidString, account.id, statementID, position, transaction.date.iso,
                                transaction.rawDescription, transaction.kind.rawValue, transaction.amountCents,
                                transaction.originalAmount?.cents, transaction.originalAmount?.currency]
                )
            }
            try Self.sortImportedStatement(statementID, in: db)
            return ImportedStatement(
                statementID: statementID,
                account: account,
                periodStart: statement.periodStart,
                periodEnd: statement.periodEnd,
                statementMonth: statement.statementMonth,
                transactionsAdded: statement.transactions.count
            )
        }
    }

    private static func findOrCreateAccount(_ read: ReadAccount, in db: Database) throws -> Account {
        if let row = try Row.fetchOne(
            db,
            sql: "SELECT id, name FROM accounts WHERE account_type = ? AND last_four = ?",
            arguments: [read.kind.rawValue, read.lastFour]
        ) {
            return Account(id: row["id"], name: row["name"], kind: read.kind, lastFour: read.lastFour)
        }
        let account = Account(id: UUID().uuidString, name: read.name, kind: read.kind, lastFour: read.lastFour)
        try db.execute(
            sql: "INSERT INTO accounts (id, name, account_type, last_four) VALUES (?, ?, ?, ?)",
            arguments: [account.id, account.name, account.kind.rawValue, account.lastFour]
        )
        return account
    }
}
