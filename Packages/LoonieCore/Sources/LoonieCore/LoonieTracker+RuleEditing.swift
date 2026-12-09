import Foundation
import GRDB

/// One row of the Rules list.
public struct RuleListItem: Identifiable, Hashable, Sendable {
    public var rule: Rule
    /// The Rule in plain words.
    public var summary: RuleSummary
    /// Stored transactions this Rule matched on the last run.
    public var matchCount: Int

    public var id: String { rule.id }
}

public enum RuleError: Error, Hashable, LocalizedError {
    case noSuchRule(String)
    /// A new order must name every Rule exactly once.
    case notEveryRule

    public var errorDescription: String? {
        switch self {
        case .noSuchRule: "That Rule no longer exists."
        case .notEveryRule: "The new order must list every Rule exactly once."
        }
    }
}

extension RuleDraft {
    /// A draft of an existing Rule, for editing it.
    public init(_ rule: Rule) {
        self.init(
            name: rule.name, match: rule.match, conditions: rule.conditions, actions: rule.actions,
            stopsProcessing: rule.stopsProcessing, isEnabled: rule.isEnabled, appliesTo: rule.appliesTo
        )
    }
}

extension LoonieTracker {
    // MARK: The list

    /// Every Rule in run order, with its summary and match count.
    public func ruleList() throws -> [RuleListItem] {
        try database.read { db in
            let names = try RuleSummaryText.Names(db)
            var counts: [String: Int] = [:]
            for row in try Row.fetchAll(db, sql: """
                SELECT j.value AS rule_id, COUNT(*) AS n
                FROM transactions t, json_each(t.matched_rule_ids_json) j
                GROUP BY j.value
                """) {
                counts[row["rule_id"]] = row["n"]
            }
            return try Self.loadRules(db).map { rule in
                RuleListItem(rule: rule, summary: RuleSummaryText.summary(of: RuleDraft(rule), names: names),
                             matchCount: counts[rule.id] ?? 0)
            }
        }
    }

    /// A Rule (or a draft in the editor) in plain words.
    public func ruleSummary(of draft: RuleDraft) throws -> RuleSummary {
        try database.read { db in RuleSummaryText.summary(of: draft, names: try RuleSummaryText.Names(db)) }
    }

    // MARK: Changing Rules

    /// Saves changes to a Rule, keeping its place in the list (and, for a
    /// Starter Rule, its Starter marker, so "Add back Starter Rules" leaves
    /// it alone), then sorts the stored transactions again. It gives exactly
    /// what `previewRule(_:replacing:)` showed for the same draft.
    @discardableResult
    public func updateRule(id: String, with draft: RuleDraft) throws -> Rule {
        try database.write { db in
            let rule = try Self.storeRule(draft, replacing: id, in: db)
            try Self.applyRules(in: db)
            return rule
        }
    }

    /// Moves a Rule to `index` in the list (0 is the top; past the end is the
    /// bottom) and sorts the stored transactions again.
    public func moveRule(id: String, to index: Int) throws {
        try database.write { db in
            var ids = try Self.loadRules(db).map(\.id)
            guard let from = ids.firstIndex(of: id) else { throw RuleError.noSuchRule(id) }
            ids.remove(at: from)
            ids.insert(id, at: min(max(index, 0), ids.count))
            try Self.storeOrder(ids, in: db)
        }
    }

    /// Puts the Rules in the given order, top first (dragging on the Mac),
    /// and sorts the stored transactions again. `ids` must name every Rule once.
    public func reorderRules(_ ids: [String]) throws {
        try database.write { db in
            let current = try Self.loadRules(db).map(\.id)
            guard ids.count == current.count, Set(ids) == Set(current) else { throw RuleError.notEveryRule }
            try Self.storeOrder(ids, in: db)
        }
    }

    /// Switches a Rule on or off. A Rule that is off is skipped, as if deleted.
    public func setRuleEnabled(id: String, _ isEnabled: Bool) throws {
        try database.write { db in
            try db.execute(sql: "UPDATE rules SET is_enabled = ? WHERE id = ?", arguments: [isEnabled, id])
            guard db.changesCount > 0 else { throw RuleError.noSuchRule(id) }
            try Self.applyRules(in: db)
        }
    }

    // MARK: Starter Rules

    /// How many Starter Rules the user has deleted (edited ones don't count).
    public func deletedStarterRuleCount() throws -> Int {
        try database.read { db in try Self.deletedStarters(in: db).count }
    }

    /// Adds back the Starter Rules the user deleted, as the app first had
    /// them, at the bottom of the list, then sorts the stored transactions
    /// again. Starter Rules the user edited are left alone.
    @discardableResult
    public func addBackStarterRules() throws -> [Rule] {
        try database.write { db in
            let missing = try Self.deletedStarters(in: db)
            guard !missing.isEmpty else { return [] }
            var priority = (try Int.fetchOne(db, sql: "SELECT MAX(priority) FROM rules") ?? 0) + 1
            for starter in missing {
                let draft = starter.draft
                try db.execute(
                    sql: """
                        INSERT INTO rules (id, name, priority, is_enabled, stop_processing, match_mode, conditions_json,
                            target_category_id, override_merchant_name, add_tags_json, exclusion_reason,
                            is_starter, starter_key)
                        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 1, ?)
                        """,
                    arguments: [
                        "starter-\(starter.key)", draft.name, priority, draft.isEnabled,
                        draft.stopsProcessing, draft.match.rawValue, RuleConditionsJSON.encode(draft.conditions),
                        draft.actions.categoryID, draft.actions.renameMerchantTo,
                        RuleConditionsJSON.encodeTags(draft.actions.addTags), draft.actions.exclude?.rawValue,
                        starter.key,
                    ]
                )
                priority += 1
            }
            try Self.applyRules(in: db)
            let keys = Set(missing.map(\.key))
            return try Self.loadRules(db).filter { $0.starterKey.map(keys.contains) ?? false }
        }
    }

    // MARK: Helpers (internal to the Core)

    /// The Rule list as it would be with `draft` saved: in place of the Rule
    /// `id`, or (when nil) as a new Rule at the top. Saving and the preview
    /// both build the list here, so they can't disagree.
    static func rules(with draft: RuleDraft, replacing id: String?, in db: Database) throws
        -> (rules: [Rule], draftRule: Rule) {
        var rules = try loadRules(db)
        if let id {
            guard let index = rules.firstIndex(where: { $0.id == id }) else { throw RuleError.noSuchRule(id) }
            let old = rules[index]
            var rule = old
            rule.name = draft.name
            rule.match = draft.match
            rule.conditions = draft.conditions
            rule.actions = draft.actions
            rule.stopsProcessing = draft.stopsProcessing
            rule.isEnabled = draft.isEnabled
            switch draft.appliesTo {
            case .allStatements:
                rule.appliesFromStatementImport = nil
                rule.earlierVersions = []
            case .futureStatementsOnly:
                // The Statements already imported keep being sorted by the
                // Rule as it was; the edit starts with the next Statement.
                let next = try nextStatementImport(in: db)
                if old.appliesFromStatementImport != next {
                    rule.earlierVersions.append(RuleVersion(keeping: old, until: next))
                }
                rule.appliesFromStatementImport = next
            }
            rules[index] = rule
            return (rules, rule)
        }
        let rule = Rule(
            id: UUID().uuidString, name: draft.name, match: draft.match, conditions: draft.conditions,
            actions: draft.actions, stopsProcessing: draft.stopsProcessing, isEnabled: draft.isEnabled,
            isStarter: false, starterKey: nil,
            appliesFromStatementImport: draft.appliesTo == .futureStatementsOnly ? try nextStatementImport(in: db) : nil
        )
        rules.insert(rule, at: 0)
        return (rules, rule)
    }

    /// Stores `draft` in the Rule list: in place of the Rule `id`, or (when
    /// nil) as a new Rule at the top. It doesn't run the Rules. Saving
    /// (`addRule`, `updateRule`) and the preview (in a savepoint it rolls
    /// back) both store the draft here.
    @discardableResult
    static func storeRule(_ draft: RuleDraft, replacing id: String?, in db: Database) throws -> Rule {
        let rule = try rules(with: draft, replacing: id, in: db).draftRule
        if id == nil {
            let top = try Int.fetchOne(db, sql: "SELECT MIN(priority) FROM rules") ?? 1
            try db.execute(
                sql: """
                    INSERT INTO rules (id, name, priority, is_enabled, stop_processing, match_mode, conditions_json,
                        target_category_id, override_merchant_name, add_tags_json, exclusion_reason,
                        applies_from_statement_import, earlier_versions_json)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """,
                arguments: [
                    rule.id, rule.name, top - 1, rule.isEnabled, rule.stopsProcessing, rule.match.rawValue,
                    RuleConditionsJSON.encode(rule.conditions), rule.actions.categoryID,
                    rule.actions.renameMerchantTo, RuleConditionsJSON.encodeTags(rule.actions.addTags),
                    rule.actions.exclude?.rawValue, rule.appliesFromStatementImport,
                    RuleVersionsJSON.encode(rule.earlierVersions),
                ]
            )
        } else {
            try db.execute(
                sql: """
                    UPDATE rules SET name = ?, is_enabled = ?, stop_processing = ?, match_mode = ?, conditions_json = ?,
                        target_category_id = ?, override_merchant_name = ?, add_tags_json = ?, exclusion_reason = ?,
                        applies_from_statement_import = ?, earlier_versions_json = ?
                    WHERE id = ?
                    """,
                arguments: [
                    rule.name, rule.isEnabled, rule.stopsProcessing, rule.match.rawValue,
                    RuleConditionsJSON.encode(rule.conditions), rule.actions.categoryID, rule.actions.renameMerchantTo,
                    RuleConditionsJSON.encodeTags(rule.actions.addTags), rule.actions.exclude?.rawValue,
                    rule.appliesFromStatementImport, RuleVersionsJSON.encode(rule.earlierVersions), id,
                ]
            )
        }
        return rule
    }

    /// The import sequence the next Statement imported will get: where a
    /// change saved as "future Statements only" starts.
    static func nextStatementImport(in db: Database) throws -> Int {
        (try Int.fetchOne(db, sql: "SELECT MAX(sequence) FROM statement_import_sequence") ?? 0) + 1
    }

    private static func storeOrder(_ ids: [String], in db: Database) throws {
        for (priority, id) in ids.enumerated() {
            try db.execute(sql: "UPDATE rules SET priority = ? WHERE id = ?", arguments: [priority, id])
        }
        try applyRules(in: db)
    }

    private static func deletedStarters(in db: Database) throws -> [StarterRules.Starter] {
        let present = Set(try String.fetchAll(db, sql: "SELECT starter_key FROM rules WHERE starter_key IS NOT NULL"))
        return StarterRules.all.filter { !present.contains($0.key) }
    }
}
