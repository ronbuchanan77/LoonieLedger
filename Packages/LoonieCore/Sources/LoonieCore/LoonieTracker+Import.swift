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
    /// Transactions not already stored from another Statement.
    public var transactionsAdded: Int
    /// Spend of the transactions added, in CAD cents.
    public var spendCents: Int
    /// Refunds this Statement brought in that were matched to purchases in
    /// earlier months, changing those months' Spend (#20).
    public var refundsInEarlierMonths: [EarlierMonthRefunds] = []
}

/// What happened to one file given to the importer.
public enum ImportOutcome: Hashable, Sendable {
    case added(ImportedStatement)
    /// This exact file was imported before; nothing changed.
    case skippedAsDuplicate(fileName: String)
    /// Not a readable Scotiabank Statement; the reason is a sentence for the user.
    case couldNotBeRead(reason: String)

    /// The Statement added, if it was.
    public var added: ImportedStatement? {
        if case .added(let statement) = self { statement } else { nil }
    }
}

extension LoonieTracker {
    /// Stores a read Statement: its Account (created the first time it's
    /// seen), the Statement and the transactions not already stored.
    ///
    /// A file imported before (same content hash) is skipped as a duplicate.
    /// A Statement that overlaps one already imported adds only the
    /// transactions whose fingerprint (see `TransactionFingerprint`) is new.
    @discardableResult
    public func importStatement(_ statement: ReadStatement, from file: StatementFile) throws -> ImportOutcome {
        try database.write { db in
            if try Self.isImported(fileHash: file.contentHash, in: db) {
                return .skippedAsDuplicate(fileName: file.name)
            }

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

            var fingerprints = TransactionFingerprint.Counter()
            var added = 0
            for (position, transaction) in statement.transactions.enumerated() {
                let fingerprint = fingerprints.next(.init(
                    accountID: account.id, dateISO: transaction.date.iso,
                    amountCents: transaction.amountCents, rawDescription: transaction.rawDescription
                ))
                try db.execute(
                    sql: "INSERT INTO statement_fingerprints (statement_id, fingerprint, statement_position) VALUES (?, ?, ?)",
                    arguments: [statementID, fingerprint, position]
                )
                if try Bool.fetchOne(db, sql: "SELECT 1 FROM transactions WHERE import_fingerprint = ?", arguments: [fingerprint]) == true {
                    continue
                }
                try db.execute(
                    sql: """
                        INSERT INTO transactions (id, account_id, statement_id, statement_position, txn_date,
                            raw_description, kind, amount_cents, original_amount_cents, original_currency,
                            import_fingerprint)
                        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                        """,
                    arguments: [UUID().uuidString, account.id, statementID, position, transaction.date.iso,
                                transaction.rawDescription, transaction.kind.rawValue, transaction.amountCents,
                                transaction.originalAmount?.cents, transaction.originalAmount?.currency,
                                fingerprint]
                )
                added += 1
            }

            try Self.sortImportedStatement(statementID, in: db)
            try Self.matchRefunds(onAccount: account.id, in: db)

            let spend = try Int.fetchOne(
                db,
                sql: "SELECT \(Spend.sumSQL()) FROM transactions t WHERE t.statement_id = ?",
                arguments: [statementID]
            ) ?? 0
            return .added(ImportedStatement(
                statementID: statementID,
                account: account,
                periodStart: statement.periodStart,
                periodEnd: statement.periodEnd,
                statementMonth: statement.statementMonth,
                transactionsAdded: added,
                spendCents: spend,
                refundsInEarlierMonths: try Self.earlierMonthRefunds(statementID: statementID, in: db)
            ))
        }
    }

    static func isImported(fileHash: String, in db: Database) throws -> Bool {
        try Bool.fetchOne(db, sql: "SELECT 1 FROM statements WHERE file_hash = ?", arguments: [fileHash]) == true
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
