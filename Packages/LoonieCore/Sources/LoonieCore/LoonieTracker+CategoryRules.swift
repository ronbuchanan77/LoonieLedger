import Foundation
import GRDB

/// What `sendMerchants(_:toCategory:)` changed, so it can be undone.
public struct CategoryRuleChange: Hashable, Sendable {
    /// The Rule that now sends the merchants to the Category.
    public var rule: RuleReference
    /// True when that Rule was made for this; false when the merchants were
    /// added to a Rule the Category already had.
    public var isNewRule: Bool
    public var merchants: [String]
    public var categoryName: String
    /// Every existing Rule it changed, as it was before, to put back on undo.
    var rulesBefore: [String: RuleDraft]
    /// Transactions whose hand-set Category it cleared, now that a Rule gives
    /// them the same one.
    var handSetCleared: [String]
    var categoryID: String
}

extension LoonieTracker {
    /// The Rule a Category's merchants get added to: the first Rule that sets
    /// the Category and is just a list of merchants (any one matching is
    /// enough), such as the Starter Rule "Transit merchants". Nil if it has none.
    public func merchantRule(forCategory categoryID: String) throws -> RuleReference? {
        try database.read { db in
            try Self.loadRules(db).first { Self.isMerchantList($0, settingCategory: categoryID) }?.reference
        }
    }

    /// Teaches the Rules that these merchants (cleaned names, as Rules see
    /// them) belong in a Category, now and in future Statements:
    ///
    /// - adds them to the Category's merchant Rule (`merchantRule(forCategory:)`),
    ///   or makes one, named like "Transit merchants", if it has none;
    /// - takes them out of the merchant lists of Rules sending them elsewhere
    ///   (a Rule left with no conditions is switched off);
    /// - if a Rule higher up would still send them elsewhere, makes a Rule
    ///   at the top for just these merchants instead;
    /// - clears hand-set Categories the Rules now give anyway.
    ///
    /// Then sorts the stored transactions again. `undo(_:)` reverses it.
    @discardableResult
    public func sendMerchants(_ merchants: [String], toCategory categoryID: String) throws -> CategoryRuleChange {
        let merchants = merchants.reduce(into: [String]()) { if !$0.contains($1) && !$1.isEmpty { $0.append($1) } }
        return try database.write { db in
            guard let categoryRow = try Row.fetchOne(db, sql: "SELECT * FROM categories WHERE id = ?", arguments: [categoryID]) else {
                throw HandEditError.unknownCategory(categoryID)
            }
            let category = Category(row: categoryRow)

            var change: CategoryRuleChange?
            try db.inSavepoint {
                change = try Self.addToMerchantRule(merchants, category: category, in: db)
                try Self.applyRules(in: db)
                return try Self.rulesSend(merchants, to: categoryID, in: db) ? .commit : .rollback
            }
            let rulesSendThem = try Self.rulesSend(merchants, to: categoryID, in: db)
            if change == nil || !rulesSendThem {
                // A Rule higher up wins: a Rule at the top for just these merchants.
                let draft = RuleDraft(
                    name: "\(merchants.prefix(3).joined(separator: ", "))\(merchants.count > 3 ? "…" : "") is \(category.name)",
                    conditions: [.merchantName(.isAnyOf(merchants))],
                    actions: RuleActions(categoryID: categoryID)
                )
                let rule = try Self.storeRule(draft, replacing: nil, in: db)
                change = CategoryRuleChange(rule: rule.reference, isNewRule: true, merchants: merchants,
                                            categoryName: category.name, rulesBefore: [:], handSetCleared: [],
                                            categoryID: categoryID)
            }

            // Hand-set Categories the Rules now give anyway go back to the Rules.
            let cleared = try String.fetchAll(db, sql: """
                SELECT id FROM transactions
                WHERE is_manual_override = 1 AND category_id = ?
                  AND normalized_merchant IN (\(databaseQuestionMarks(count: max(merchants.count, 1))))
                """, arguments: StatementArguments([categoryID] + (merchants.isEmpty ? [""] : merchants)))
            if !cleared.isEmpty {
                try db.execute(sql: """
                    UPDATE transactions SET is_manual_override = 0
                    WHERE id IN (\(databaseQuestionMarks(count: cleared.count)))
                    """, arguments: StatementArguments(cleared))
            }
            change?.handSetCleared = cleared
            try Self.applyRules(in: db)
            return change!
        }
    }

    /// Reverses `sendMerchants(_:toCategory:)`: the Rules go back to how they
    /// were and the hand-set Categories it cleared are set again.
    public func undo(_ change: CategoryRuleChange) throws {
        try database.write { db in
            if change.isNewRule {
                try db.execute(sql: "DELETE FROM rules WHERE id = ?", arguments: [change.rule.id])
            }
            for (id, draft) in change.rulesBefore {
                try Self.storeRule(draft, replacing: id, in: db)
            }
            if !change.handSetCleared.isEmpty {
                try db.execute(sql: """
                    UPDATE transactions SET is_manual_override = 1, category_id = ?
                    WHERE id IN (\(databaseQuestionMarks(count: change.handSetCleared.count)))
                    """, arguments: StatementArguments([change.categoryID] + change.handSetCleared))
            }
            try Self.applyRules(in: db)
        }
    }

    // MARK: Helpers

    /// Adds `merchants` to the Category's merchant Rule (or a new one) and
    /// takes them out of other Rules' merchant lists. Doesn't run the Rules.
    private static func addToMerchantRule(_ merchants: [String], category: Category,
                                          in db: Database) throws -> CategoryRuleChange {
        let rules = try loadRules(db)
        var before: [String: RuleDraft] = [:]

        // Out of other Rules' exact merchant lists.
        for rule in rules where rule.actions.categoryID != category.id && isPlainlyEditable(rule) {
            var draft = RuleDraft(rule)
            var changed = false
            draft.conditions = draft.conditions.compactMap { condition in
                guard case .merchantName(.isAnyOf(let names)) = condition else { return condition }
                let kept = names.filter { name in !merchants.contains { fold($0) == fold(name) } }
                guard kept.count != names.count else { return condition }
                changed = true
                return kept.isEmpty ? nil : .merchantName(.isAnyOf(kept))
            }
            guard changed else { continue }
            if draft.conditions.isEmpty { draft.conditions = rule.conditions; draft.isEnabled = false }
            before[rule.id] = RuleDraft(rule)
            try storeRule(draft, replacing: rule.id, in: db)
        }

        if let rule = rules.first(where: { isMerchantList($0, settingCategory: category.id) }) {
            var draft = RuleDraft(rule)
            draft.match = .any
            if let index = draft.conditions.firstIndex(where: {
                if case .merchantName(.isAnyOf) = $0 { true } else { false }
            }), case .merchantName(.isAnyOf(let names)) = draft.conditions[index] {
                let added = merchants.filter { merchant in !names.contains { fold($0) == fold(merchant) } }
                draft.conditions[index] = .merchantName(.isAnyOf(names + added))
            } else {
                draft.conditions.append(.merchantName(.isAnyOf(merchants)))
            }
            if before[rule.id] == nil { before[rule.id] = RuleDraft(rule) }
            try storeRule(draft, replacing: rule.id, in: db)
            return CategoryRuleChange(rule: rule.reference, isNewRule: false, merchants: merchants,
                                      categoryName: category.name, rulesBefore: before, handSetCleared: [],
                                      categoryID: category.id)
        }

        let rule = try storeRule(RuleDraft(
            name: "\(category.name) merchants",
            match: .any,
            conditions: [.merchantName(.isAnyOf(merchants))],
            actions: RuleActions(categoryID: category.id)
        ), replacing: nil, in: db)
        return CategoryRuleChange(rule: rule.reference, isNewRule: true, merchants: merchants,
                                  categoryName: category.name, rulesBefore: before, handSetCleared: [],
                                  categoryID: category.id)
    }

    /// Whether the Rules alone (ignoring hand edits) put every stored
    /// transaction of these merchants in the Category, and would put a new
    /// one there.
    private static func rulesSend(_ merchants: [String], to categoryID: String, in db: Database) throws -> Bool {
        let engine = RulesEngine(rules: try loadRules(db))
        let rows = try ruleInputRows(in: db).filter { merchants.contains($0["normalized_merchant"] as String) }
        for row in rows {
            var handEdits = handEdits(row)
            handEdits.categoryID = nil
            if engine.outcome(for: ruleSubject(row), handEdits: handEdits).categoryID != categoryID { return false }
        }
        return true
    }

    /// A Rule that sets `categoryID` and is only a list of merchants: on,
    /// for every Statement, any one condition enough, every condition about
    /// the merchant or description, no rename or Exclude.
    static func isMerchantList(_ rule: Rule, settingCategory categoryID: String) -> Bool {
        guard rule.actions.categoryID == categoryID, rule.isEnabled, isPlainlyEditable(rule),
              rule.actions.renameMerchantTo == nil, rule.actions.exclude == nil,
              rule.match == .any || rule.conditions.count == 1, !rule.conditions.isEmpty else { return false }
        return rule.conditions.allSatisfy {
            switch $0 {
            case .merchantName, .rawDescription: true
            default: false
            }
        }
    }

    /// A Rule whose whole state a draft holds, so changing and restoring it
    /// loses nothing (no "future Statements only" history).
    private static func isPlainlyEditable(_ rule: Rule) -> Bool {
        rule.appliesFromStatementImport == nil && rule.earlierVersions.isEmpty
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}
