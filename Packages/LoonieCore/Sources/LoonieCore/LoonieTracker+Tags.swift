import Foundation
import GRDB

/// Why a Tag change couldn't be made. Nothing is changed when one is thrown.
public enum TagError: Error, Hashable, Sendable {
    /// The name has no letters or digits once cleaned (`#`, spaces…).
    case blankName
}

extension TagError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .blankName: "A Tag needs at least one letter or digit."
        }
    }
}

/// One Tag in the Tags summary: its Spend and how many transactions carry it.
public struct TagSummary: Identifiable, Hashable, Sendable {
    /// The cleaned name, without `#`.
    public var name: String
    /// Spend of its transactions, CAD cents (Transfers and Excluded left out).
    public var spendCents: Int
    /// Every transaction carrying the Tag, counted in Spend or not.
    public var transactionCount: Int

    public var id: String { name }
}

extension LoonieTracker {
    // MARK: Queries

    /// Every Tag on a transaction or in a Rule, with its Spend and count
    /// (only transactions dated in `period` when given), largest Spend
    /// first, then by name. A Tag only Rules add, or with nothing in the
    /// period, is listed with no Spend.
    public func tagSummaries(in period: SpendPeriod? = nil) throws -> [TagSummary] {
        try database.read { db in
            var sql = """
                SELECT g.name, COUNT(*) AS n, \(Spend.sumSQL()) AS spend
                FROM transaction_tags tt
                JOIN tags g ON g.id = tt.tag_id
                JOIN transactions t ON t.id = tt.transaction_id
                """
            var arguments: StatementArguments = []
            if let period {
                sql += " WHERE \(Spend.monthSQL()) BETWEEN ? AND ?"
                arguments = [period.first.iso, period.last.iso]
            }
            sql += " GROUP BY g.name"
            var summaries: [String: TagSummary] = [:]
            for name in try String.fetchAll(db, sql: "SELECT DISTINCT g.name FROM tags g JOIN transaction_tags tt ON tt.tag_id = g.id")
                + (try Self.loadRules(db).flatMap(\.actions.addTags)) {
                summaries[name] = TagSummary(name: name, spendCents: 0, transactionCount: 0)
            }
            for row in try Row.fetchAll(db, sql: sql, arguments: arguments) {
                let name: String = row["name"]
                summaries[name] = TagSummary(name: name, spendCents: row["spend"], transactionCount: row["n"])
            }
            return summaries.values.sorted { ($0.spendCents, $1.name) > ($1.spendCents, $0.name) }
        }
    }

    // MARK: On transactions, by hand

    /// Adds a Tag by hand. It stays through Rule re-runs until removed by hand.
    public func addTag(_ name: String, toTransaction id: String) throws {
        try addTag(name, toTransactions: [id])
    }

    /// Adds the same Tag by hand to every transaction in `ids` (Add a Tag on
    /// a selection). All or nothing.
    public func addTag(_ name: String, toTransactions ids: [String]) throws {
        let tag = try Self.cleanedTagName(name)
        try editHandTags(of: ids) { added, removed in
            if !added.contains(tag) { added.append(tag) }
            removed.removeAll { $0 == tag }
        }
    }

    /// Takes a Tag off by hand, a Tag a Rule adds included: Rule re-runs
    /// don't bring it back until it is added again by hand.
    public func removeTag(_ name: String, fromTransaction id: String) throws {
        let tag = TagName.cleaned(name)
        guard !tag.isEmpty else { return }
        try editHandTags(of: [id]) { added, removed in
            added.removeAll { $0 == tag }
            if !removed.contains(tag) { removed.append(tag) }
        }
    }

    // MARK: Everywhere

    /// Renames a Tag on every transaction and inside every Rule that adds it.
    /// Renaming onto an existing Tag merges the two. Returns the new name,
    /// cleaned (`#Greece 2026` → `greece-2026`).
    @discardableResult
    public func renameTag(_ oldName: String, to newName: String) throws -> String {
        let old = TagName.cleaned(oldName)
        let new = try Self.cleanedTagName(newName)
        guard !old.isEmpty, old != new else { return new }
        try rewriteTagEverywhere(old) { tags in
            TagName.cleaned(tags.map { $0 == old ? new : $0 })
        }
        return new
    }

    /// Removes a Tag from every transaction. It is taken out of the Rules
    /// that add it too, so re-runs and later imports don't bring it back.
    public func deleteTag(_ name: String) throws {
        let tag = TagName.cleaned(name)
        guard !tag.isEmpty else { return }
        try rewriteTagEverywhere(tag) { tags in tags.filter { $0 != tag } }
    }

    // MARK: Helpers

    private static func cleanedTagName(_ name: String) throws -> String {
        let tag = TagName.cleaned(name)
        guard !tag.isEmpty else { throw TagError.blankName }
        return tag
    }

    /// Changes the Tags added and removed by hand on `ids`, then re-runs the
    /// Rules for just those transactions.
    private func editHandTags(of ids: [String], _ change: (inout [String], inout [String]) -> Void) throws {
        try database.write { db in
            try Self.requireTransactions(ids, in: db)
            for row in try Self.handTagRows(in: db, ids: ids) {
                var added = RuleConditionsJSON.decodeTags(row["manual_tags_added_json"])
                var removed = RuleConditionsJSON.decodeTags(row["manual_tags_removed_json"])
                change(&added, &removed)
                try Self.storeHandTags(added: added, removed: removed, forTransaction: row["id"], in: db)
            }
            try Self.applyRules(in: db, transactionIDs: ids)
            try Self.forgetUnusedTags(in: db)
        }
    }

    /// Rewrites `tag` in every Rule's Tags and every transaction's hand Tags
    /// with `rewrite`, then re-runs all Rules.
    private func rewriteTagEverywhere(_ tag: String, _ rewrite: @escaping ([String]) -> [String]) throws {
        try database.write { db in
            for rule in try Self.loadRules(db) where rule.actions.addTags.contains(tag) {
                try db.execute(sql: "UPDATE rules SET add_tags_json = ? WHERE id = ?",
                               arguments: [RuleConditionsJSON.encodeTags(rewrite(rule.actions.addTags)), rule.id])
            }
            for row in try Self.handTagRows(in: db) {
                let added = RuleConditionsJSON.decodeTags(row["manual_tags_added_json"])
                let removed = RuleConditionsJSON.decodeTags(row["manual_tags_removed_json"])
                guard added.contains(tag) || removed.contains(tag) else { continue }
                let newAdded = rewrite(added)
                // When merging, a Tag the user added wins over one they removed.
                let newRemoved = rewrite(removed).filter { !newAdded.contains($0) }
                try Self.storeHandTags(added: newAdded, removed: newRemoved, forTransaction: row["id"], in: db)
            }
            try Self.applyRules(in: db)
            try Self.forgetUnusedTags(in: db)
        }
    }

    /// The hand Tags of `ids`, or of every transaction with any.
    private static func handTagRows(in db: Database, ids: [String]? = nil) throws -> [Row] {
        if let ids {
            guard !ids.isEmpty else { return [] }
            return try Row.fetchAll(db, sql: """
                SELECT id, manual_tags_added_json, manual_tags_removed_json FROM transactions
                WHERE id IN (\(databaseQuestionMarks(count: ids.count)))
                """, arguments: StatementArguments(ids))
        }
        return try Row.fetchAll(db, sql: """
            SELECT id, manual_tags_added_json, manual_tags_removed_json FROM transactions
            WHERE manual_tags_added_json != '[]' OR manual_tags_removed_json != '[]'
            """)
    }

    private static func storeHandTags(added: [String], removed: [String], forTransaction id: String, in db: Database) throws {
        try db.execute(
            sql: "UPDATE transactions SET manual_tags_added_json = ?, manual_tags_removed_json = ? WHERE id = ?",
            arguments: [RuleConditionsJSON.encodeTags(added), RuleConditionsJSON.encodeTags(removed), id]
        )
    }

    /// Drops Tag rows no transaction carries any more.
    private static func forgetUnusedTags(in db: Database) throws {
        try db.execute(sql: "DELETE FROM tags WHERE id NOT IN (SELECT tag_id FROM transaction_tags)")
    }
}
