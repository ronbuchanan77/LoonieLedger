import GRDB

extension Migration {
    /// Accounts, the Statements imported for them and the transactions each
    /// Statement brought in (LoonieLedger.md §4). Money is integer CAD cents.
    /// Balances are never stored (ADR 0001).
    static let v1AccountsStatementsTransactions = Migration(identifier: "v1_accounts_statements_transactions") { db in
        try db.execute(sql: """
            CREATE TABLE accounts (
                id TEXT PRIMARY KEY,
                name TEXT NOT NULL,
                institution TEXT NOT NULL DEFAULT 'Scotiabank',
                account_type TEXT NOT NULL,          -- 'bank' | 'credit_card'
                currency TEXT NOT NULL DEFAULT 'CAD',
                last_four TEXT NOT NULL,
                UNIQUE (account_type, last_four)
            );

            CREATE TABLE statements (
                id TEXT PRIMARY KEY,
                account_id TEXT NOT NULL REFERENCES accounts(id),
                file_name TEXT NOT NULL,
                file_hash TEXT UNIQUE NOT NULL,
                period_start DATE NOT NULL,
                period_end DATE NOT NULL,
                statement_month TEXT NOT NULL,       -- 'YYYY-MM': the month period_end falls in
                imported_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
            );

            CREATE TABLE transactions (
                id TEXT PRIMARY KEY,
                account_id TEXT NOT NULL REFERENCES accounts(id),
                statement_id TEXT NOT NULL REFERENCES statements(id) ON DELETE CASCADE,
                statement_position INTEGER NOT NULL, -- order printed on the Statement
                txn_date DATE NOT NULL,
                raw_description TEXT NOT NULL,
                kind TEXT NOT NULL DEFAULT 'purchase', -- 'purchase' | 'refund' | 'card_payment' | 'cash_back'
                amount_cents INTEGER NOT NULL,       -- CAD cents. Positive = Spend, negative = money back
                original_amount_cents INTEGER,       -- Set when converted from USD
                original_currency TEXT,
                created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
            );

            CREATE INDEX transactions_by_date ON transactions (txn_date);
            CREATE INDEX transactions_by_statement ON transactions (statement_id);
            """)
    }
}
