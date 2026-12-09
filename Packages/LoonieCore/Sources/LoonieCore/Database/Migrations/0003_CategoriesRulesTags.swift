import GRDB

extension Migration {
    /// Categories (with the defaults), Rules, Tags, and on each transaction
    /// its cleaned merchant name and what the Rules and hand edits made of it
    /// (LoonieLedger.md §4 and the M1 spec's Schema).
    ///
    /// Hand edits live in their own `manual_*` columns, apart from the Rule
    /// results, so re-running Rules never overwrites them. A hand-set
    /// Category is `category_id` with `is_manual_override = 1`.
    static let v3CategoriesRulesTags = Migration(identifier: "v3_categories_rules_tags") { db in
        try db.execute(sql: """
            CREATE TABLE categories (
                id TEXT PRIMARY KEY,
                name TEXT UNIQUE NOT NULL,
                color_hex TEXT NOT NULL,
                icon_name TEXT NOT NULL,              -- SF Symbol name
                is_transfer BOOLEAN NOT NULL DEFAULT 0, -- never counted as Spend
                is_deletable BOOLEAN NOT NULL DEFAULT 1, -- 0 for Uncategorized
                sort_order INTEGER NOT NULL
            );

            CREATE TRIGGER categories_keep_undeletable
            BEFORE DELETE ON categories WHEN OLD.is_deletable = 0
            BEGIN SELECT RAISE(ABORT, 'This Category cannot be deleted'); END;

            CREATE TABLE rules (
                id TEXT PRIMARY KEY,
                name TEXT NOT NULL,
                priority INTEGER NOT NULL,            -- lowest runs first
                is_enabled BOOLEAN NOT NULL DEFAULT 1,
                stop_processing BOOLEAN NOT NULL DEFAULT 0,
                match_mode TEXT NOT NULL DEFAULT 'all', -- 'all' | 'any'
                conditions_json TEXT NOT NULL,        -- see RuleConditionsJSON
                target_category_id TEXT REFERENCES categories(id) ON DELETE SET NULL,
                override_merchant_name TEXT,
                add_tags_json TEXT NOT NULL DEFAULT '[]',
                exclusion_reason TEXT,                -- 'work' | 'paid_back' | 'not_mine' | 'other'
                applies_from_statement_import INTEGER, -- NULL: every Statement; else statements.import_sequence >= this
                is_starter BOOLEAN NOT NULL DEFAULT 0,
                starter_key TEXT UNIQUE,              -- stable id of a Starter Rule
                created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
            );

            CREATE TABLE tags (
                id TEXT PRIMARY KEY,
                name TEXT UNIQUE NOT NULL,
                color_hex TEXT
            );

            CREATE TABLE transaction_tags (
                transaction_id TEXT NOT NULL REFERENCES transactions(id) ON DELETE CASCADE,
                tag_id TEXT NOT NULL REFERENCES tags(id) ON DELETE CASCADE,
                PRIMARY KEY (transaction_id, tag_id)
            );

            -- Hands out import sequence numbers that are never reused, even
            -- after a Statement is removed, for "future Statements only" Rules.
            CREATE TABLE statement_import_sequence (
                sequence INTEGER PRIMARY KEY AUTOINCREMENT
            );
            ALTER TABLE statements ADD COLUMN import_sequence INTEGER NOT NULL DEFAULT 0;

            ALTER TABLE transactions ADD COLUMN normalized_merchant TEXT NOT NULL DEFAULT ''; -- cleaned from raw_description
            ALTER TABLE transactions ADD COLUMN merchant_name TEXT NOT NULL DEFAULT '';       -- shown: hand ?? Rule rename ?? normalized
            -- What the Rules (and hand edits) say. NULL category_id is read as Uncategorized.
            ALTER TABLE transactions ADD COLUMN category_id TEXT REFERENCES categories(id);
            ALTER TABLE transactions ADD COLUMN category_rule_id TEXT REFERENCES rules(id) ON DELETE SET NULL;
            ALTER TABLE transactions ADD COLUMN matched_rule_ids_json TEXT NOT NULL DEFAULT '[]';
            ALTER TABLE transactions ADD COLUMN is_excluded BOOLEAN NOT NULL DEFAULT 0;
            ALTER TABLE transactions ADD COLUMN exclusion_reason TEXT;
            ALTER TABLE transactions ADD COLUMN exclusion_note TEXT;
            ALTER TABLE transactions ADD COLUMN exclusion_rule_id TEXT REFERENCES rules(id) ON DELETE SET NULL;
            -- Hand edits, never touched by Rule re-runs.
            ALTER TABLE transactions ADD COLUMN is_manual_override BOOLEAN NOT NULL DEFAULT 0; -- category_id was set by hand
            ALTER TABLE transactions ADD COLUMN manual_merchant_name TEXT;
            ALTER TABLE transactions ADD COLUMN manual_tags_added_json TEXT NOT NULL DEFAULT '[]';
            ALTER TABLE transactions ADD COLUMN manual_tags_removed_json TEXT NOT NULL DEFAULT '[]';
            ALTER TABLE transactions ADD COLUMN manual_exclusion_reason TEXT;
            ALTER TABLE transactions ADD COLUMN manual_exclusion_note TEXT;
            ALTER TABLE transactions ADD COLUMN is_manually_put_back BOOLEAN NOT NULL DEFAULT 0;

            CREATE INDEX transactions_by_category ON transactions (category_id);
            """)

        let defaults: [(id: String, name: String, color: String, icon: String, isTransfer: Bool, isDeletable: Bool)] = [
            ("housing", "Housing", "#33507A", "house", false, true),
            ("groceries", "Groceries", "#1F7A6E", "cart", false, true),
            ("dining", "Dining", "#C4532F", "fork.knife", false, true),
            ("utilities", "Utilities", "#6F52A1", "bolt", false, true),
            ("transit", "Transit", "#9A5F12", "car", false, true),
            ("shopping", "Shopping", "#2F6FC0", "bag", false, true),
            ("subscriptions", "Subscriptions", "#A33D6C", "repeat", false, true),
            ("health", "Health", "#4F7D2C", "cross.case", false, true),
            ("travel", "Travel", "#0D7590", "airplane", false, true),
            ("uncategorized", "Uncategorized", "#5F6672", "questionmark.circle", false, false),
            ("transfer", "Transfer", "#8A8F98", "arrow.left.arrow.right", true, true),
        ]
        for (order, category) in defaults.enumerated() {
            try db.execute(
                sql: """
                    INSERT INTO categories (id, name, color_hex, icon_name, is_transfer, is_deletable, sort_order)
                    VALUES (?, ?, ?, ?, ?, ?, ?)
                    """,
                arguments: [category.id, category.name, category.color, category.icon,
                            category.isTransfer, category.isDeletable, order]
            )
        }

        // Transactions imported before this migration get their merchant names now.
        let existing = try Row.fetchAll(db, sql: "SELECT id, raw_description FROM transactions")
        for row in existing {
            let name = MerchantName.cleaned(row["raw_description"])
            try db.execute(
                sql: "UPDATE transactions SET normalized_merchant = ?, merchant_name = ? WHERE id = ?",
                arguments: [name, name, row["id"] as String]
            )
        }
    }
}
