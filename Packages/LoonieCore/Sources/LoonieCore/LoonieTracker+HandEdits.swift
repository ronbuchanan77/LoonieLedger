import Foundation
import GRDB

/// Why a hand edit couldn't be made. Nothing is changed when one is thrown.
public enum HandEditError: Error, Hashable, Sendable {
    case unknownTransaction(String)
    case unknownCategory(String)
}

/// Why a transaction has its Category, for the details panel.
public struct CategoryExplanation: Hashable, Sendable {
    public var category: Category
    /// A Rule, the user, or no Rule.
    public var source: CategorySource
    /// Every Rule that matched, top to bottom (the one that set the Category
    /// among them).
    public var matchedRules: [RuleReference]
    /// What the Rules alone give it: what "Go back to what the Rules say"
    /// would leave. The same as `category` unless it was set by hand.
    public var whatTheRulesSay: RulesCategory

    /// One line: `From Rule "…"`, `You set this` or `No Rule matches`.
    public var summary: String { source.summary }
}

/// A Category as the Rules give it, ignoring any hand edit.
public struct RulesCategory: Hashable, Sendable {
    public var category: Category
    /// `.rule` or `.noRule`, never `.setByHand`.
    public var source: CategorySource

    public init(category: Category, source: CategorySource) {
        self.category = category
        self.source = source
    }
}

extension CategorySource {
    /// Why, in one line: `From Rule "…"`, `You set this` or `No Rule matches`.
    public var summary: String {
        switch self {
        case .rule(let rule): "From Rule \"\(rule.name)\""
        case .setByHand: "You set this"
        case .noRule: "No Rule matches"
        }
    }
}

extension LoonieTracker {
    // MARK: Category

    /// Sets the Category by hand. It is kept apart from what the Rules say,
    /// so no Rule re-run changes it until `resetCategory(forTransaction:)`.
    public func setCategory(_ categoryID: String, forTransaction id: String) throws {
        try setCategory(categoryID, forTransactions: [id])
    }

    /// Sets the same Category by hand on every transaction in `ids` (Set
    /// Category on a selection). All or nothing.
    public func setCategory(_ categoryID: String, forTransactions ids: [String]) throws {
        try database.write { db in
            guard try Bool.fetchOne(db, sql: "SELECT 1 FROM categories WHERE id = ?", arguments: [categoryID]) != nil else {
                throw HandEditError.unknownCategory(categoryID)
            }
            try Self.requireTransactions(ids, in: db)
            try Self.updateTransactions(ids, set: "category_id = ?, is_manual_override = 1", [categoryID], in: db)
            try Self.applyRules(in: db, transactionIDs: ids)
        }
    }

    /// "Go back to what the Rules say": removes a Category set by hand.
    public func resetCategory(forTransaction id: String) throws {
        try database.write { db in
            try Self.requireTransactions([id], in: db)
            try Self.updateTransactions([id], set: "is_manual_override = 0", [], in: db)
            try Self.applyRules(in: db, transactionIDs: [id])
        }
    }

    /// Why a transaction has its Category, and every Rule that matched.
    public func whyCategory(forTransaction id: String) throws -> CategoryExplanation {
        try database.read { db in
            guard let listed = try Self.listItems(in: db, id: id).first,
                  let row = try Self.ruleInputRows(in: db, transactionIDs: [id]).first else {
                throw HandEditError.unknownTransaction(id)
            }
            var withoutHandCategory = Self.handEdits(row)
            withoutHandCategory.categoryID = nil
            let rules = try Self.loadRules(db)
            let outcome = RulesEngine(rules: rules).outcome(for: Self.ruleSubject(row), handEdits: withoutHandCategory)
            let rulesCategory = try Row.fetchOne(db, sql: "SELECT * FROM categories WHERE id = ?",
                                                 arguments: [outcome.categoryID]).map(Category.init(row:))
            let rulesSource: CategorySource = outcome.categoryRuleID
                .flatMap { ruleID in rules.first { $0.id == ruleID } }
                .map { .rule($0.reference) } ?? .noRule
            return CategoryExplanation(
                category: listed.category,
                source: listed.categorySource,
                matchedRules: listed.matchedRules,
                whatTheRulesSay: RulesCategory(category: rulesCategory ?? listed.category, source: rulesSource)
            )
        }
    }

    // MARK: Merchant name and note

    /// Shows the transaction under `name`, ahead of any Rule rename. A blank
    /// name goes back to what the Rules (or the bank description) say.
    public func setMerchantName(_ name: String?, forTransaction id: String) throws {
        try database.write { db in
            try Self.requireTransactions([id], in: db)
            try Self.updateTransactions([id], set: "manual_merchant_name = ?", [Self.trimmedOrNil(name)], in: db)
            try Self.applyRules(in: db, transactionIDs: [id])
        }
    }

    /// Keeps the user's own note on a transaction. A blank note removes it.
    public func setNote(_ note: String?, forTransaction id: String) throws {
        try database.write { db in
            try Self.requireTransactions([id], in: db)
            try Self.updateTransactions([id], set: "notes = ?", [Self.trimmedOrNil(note)], in: db)
        }
    }

    // MARK: Helpers

    private static func requireTransactions(_ ids: [String], in db: Database) throws {
        for id in ids where try Bool.fetchOne(db, sql: "SELECT 1 FROM transactions WHERE id = ?", arguments: [id]) == nil {
            throw HandEditError.unknownTransaction(id)
        }
    }

    private static func updateTransactions(_ ids: [String], set assignments: String,
                                           _ values: [(any DatabaseValueConvertible)?], in db: Database) throws {
        guard !ids.isEmpty else { return }
        var arguments = StatementArguments(values)
        arguments += StatementArguments(ids)
        try db.execute(
            sql: "UPDATE transactions SET \(assignments) WHERE id IN (\(databaseQuestionMarks(count: ids.count)))",
            arguments: arguments
        )
    }

    private static func trimmedOrNil(_ text: String?) -> String? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }
}
