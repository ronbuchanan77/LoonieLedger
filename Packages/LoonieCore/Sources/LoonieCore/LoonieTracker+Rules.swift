import Foundation
import GRDB
import StatementReader

extension LoonieTracker {
    /// Every Rule, top (runs first) to bottom.
    public func rules() throws -> [Rule] {
        try database.read(Self.loadRules)
    }

    /// Saves a new Rule at the top of the list and sorts the stored
    /// transactions again (only future Statements' if it is future-only).
    @discardableResult
    public func addRule(_ draft: RuleDraft) throws -> Rule {
        try database.write { db in
            let top = try Int.fetchOne(db, sql: "SELECT MIN(priority) FROM rules") ?? 1
            var appliesFrom: Int?
            if draft.appliesTo == .futureStatementsOnly {
                appliesFrom = (try Int.fetchOne(db, sql: "SELECT MAX(sequence) FROM statement_import_sequence") ?? 0) + 1
            }
            let rule = Rule(
                id: UUID().uuidString, name: draft.name, match: draft.match, conditions: draft.conditions,
                actions: draft.actions, stopsProcessing: draft.stopsProcessing, isEnabled: draft.isEnabled,
                isStarter: false, starterKey: nil, appliesFromStatementImport: appliesFrom
            )
            try db.execute(
                sql: """
                    INSERT INTO rules (id, name, priority, is_enabled, stop_processing, match_mode, conditions_json,
                        target_category_id, override_merchant_name, add_tags_json, exclusion_reason,
                        applies_from_statement_import)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """,
                arguments: [
                    rule.id, rule.name, top - 1, rule.isEnabled, rule.stopsProcessing, rule.match.rawValue,
                    RuleConditionsJSON.encode(rule.conditions), rule.actions.categoryID,
                    rule.actions.renameMerchantTo, RuleConditionsJSON.encodeTags(rule.actions.addTags),
                    rule.actions.exclude?.rawValue, appliesFrom,
                ]
            )
            try Self.applyRules(in: db)
            return rule
        }
    }

    /// Deletes a Rule (a Starter Rule too) and sorts the stored transactions again.
    public func deleteRule(id: String) throws {
        try database.write { db in
            try db.execute(sql: "DELETE FROM rules WHERE id = ?", arguments: [id])
            try Self.applyRules(in: db)
        }
    }

    // MARK: - Running the Rules (internal to the Core)

    /// Called once a Statement's transactions are stored: gives the Statement
    /// its import sequence, cleans its merchant names and runs the Rules.
    static func sortImportedStatement(_ statementID: String, in db: Database) throws {
        try db.execute(sql: "INSERT INTO statement_import_sequence DEFAULT VALUES")
        try db.execute(sql: "UPDATE statements SET import_sequence = ? WHERE id = ?",
                       arguments: [db.lastInsertedRowID, statementID])
        let rows = try Row.fetchAll(db, sql: "SELECT id, raw_description FROM transactions WHERE statement_id = ?",
                                    arguments: [statementID])
        for row in rows {
            try db.execute(sql: "UPDATE transactions SET normalized_merchant = ? WHERE id = ?",
                           arguments: [MerchantName.cleaned(row["raw_description"]), row["id"] as String])
        }
        try applyRules(in: db, statementID: statementID)
    }

    /// Runs the Rules over stored transactions (one Statement's, the given
    /// transactions, or all) and stores the results. Hand edits are read,
    /// never written.
    static func applyRules(in db: Database, statementID: String? = nil, transactionIDs: [String]? = nil) throws {
        try runRules(on: ruleInputRows(in: db, statementID: statementID, transactionIDs: transactionIDs), in: db)
        // A matched Refund follows its purchase's exclusion (#20).
        try inheritPurchaseExclusions(in: db, statementID: statementID, transactionIDs: transactionIDs)
    }

    /// Runs the Rules over the given `ruleInputRows` and stores the results.
    static func runRules(on rows: [Row], in db: Database) throws {
        let engine = RulesEngine(rules: try loadRules(db))
        for row in rows {
            try store(engine.outcome(for: ruleSubject(row), handEdits: handEdits(row)),
                      forTransaction: row["id"], in: db)
        }
    }

    /// What the Rules engine needs of each stored transaction (one
    /// Statement's, the given transactions, or all): read with
    /// `ruleSubject(_:)` and `handEdits(_:)`.
    static func ruleInputRows(in db: Database, statementID: String? = nil, transactionIDs: [String]? = nil) throws -> [Row] {
        var sql = """
            SELECT t.id, t.normalized_merchant, t.raw_description, t.amount_cents, t.kind, t.account_id, t.txn_date,
                   s.import_sequence, t.category_id, t.is_manual_override, t.manual_merchant_name,
                   t.manual_tags_added_json, t.manual_tags_removed_json, t.manual_exclusion_reason,
                   t.manual_exclusion_note, t.is_manually_put_back
            FROM transactions t JOIN statements s ON s.id = t.statement_id
            """
        var arguments: StatementArguments = []
        if let statementID {
            sql += " WHERE t.statement_id = ?"
            arguments = [statementID]
        } else if let transactionIDs {
            guard !transactionIDs.isEmpty else { return [] }
            sql += " WHERE t.id IN (\(databaseQuestionMarks(count: transactionIDs.count)))"
            arguments = StatementArguments(transactionIDs)
        }
        return try Row.fetchAll(db, sql: sql, arguments: arguments)
    }

    static func ruleSubject(_ row: Row) -> RuleSubject {
        RuleSubject(
            merchantName: row["normalized_merchant"],
            rawDescription: row["raw_description"],
            amountCents: row["amount_cents"],
            kind: TransactionKind(rawValue: row["kind"]) ?? .purchase,
            accountID: row["account_id"],
            date: CalendarDate(iso: row["txn_date"]) ?? CalendarDate(year: 2000, month: 1, day: 1),
            statementImportSequence: row["import_sequence"]
        )
    }

    static func handEdits(_ row: Row) -> HandEdits {
        HandEdits(
            categoryID: row["is_manual_override"] ? row["category_id"] : nil,
            merchantName: row["manual_merchant_name"],
            tagsAdded: RuleConditionsJSON.decodeTags(row["manual_tags_added_json"]),
            tagsRemoved: RuleConditionsJSON.decodeTags(row["manual_tags_removed_json"]),
            exclusion: (row["manual_exclusion_reason"] as String?)
                .flatMap(ExclusionReason.init(rawValue:))
                .map { HandExclusion(reason: $0, note: row["manual_exclusion_note"]) },
            isPutBack: row["is_manually_put_back"]
        )
    }

    private static func store(_ outcome: RulesOutcome, forTransaction id: String, in db: Database) throws {
        try db.execute(
            sql: """
                UPDATE transactions SET merchant_name = ?, category_id = ?, category_rule_id = ?,
                    matched_rule_ids_json = ?, is_excluded = ?, exclusion_reason = ?, exclusion_note = ?,
                    exclusion_rule_id = ?
                WHERE id = ?
                """,
            arguments: [
                outcome.merchantName, outcome.categoryID, outcome.categoryRuleID,
                RuleConditionsJSON.encodeTags(outcome.matchedRuleIDs), outcome.exclusion != nil,
                outcome.exclusion?.reason.rawValue, outcome.exclusion?.note, outcome.exclusion?.ruleID, id,
            ]
        )
        try db.execute(sql: "DELETE FROM transaction_tags WHERE transaction_id = ?", arguments: [id])
        for tag in outcome.tags {
            try db.execute(sql: "INSERT OR IGNORE INTO tags (id, name) VALUES (?, ?)",
                           arguments: [UUID().uuidString, tag])
            try db.execute(
                sql: "INSERT OR IGNORE INTO transaction_tags (transaction_id, tag_id) SELECT ?, id FROM tags WHERE name = ?",
                arguments: [id, tag]
            )
        }
    }

    static func loadRules(_ db: Database) throws -> [Rule] {
        try Row.fetchAll(db, sql: "SELECT * FROM rules ORDER BY priority, created_at, id").map { row in
            Rule(
                id: row["id"],
                name: row["name"],
                match: RuleMatch(rawValue: row["match_mode"]) ?? .all,
                conditions: try RuleConditionsJSON.decode(row["conditions_json"]),
                actions: RuleActions(
                    categoryID: row["target_category_id"],
                    addTags: RuleConditionsJSON.decodeTags(row["add_tags_json"]),
                    renameMerchantTo: row["override_merchant_name"],
                    exclude: (row["exclusion_reason"] as String?).flatMap(ExclusionReason.init(rawValue:))
                ),
                stopsProcessing: row["stop_processing"],
                isEnabled: row["is_enabled"],
                isStarter: row["is_starter"],
                starterKey: row["starter_key"],
                appliesFromStatementImport: row["applies_from_statement_import"]
            )
        }
    }
}
