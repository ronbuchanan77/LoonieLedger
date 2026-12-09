import GRDB
import StatementReader

/// What saving a draft Rule would do, worked out without saving it.
public struct RulePreview: Hashable, Sendable {
    /// Stored transactions the draft's conditions match, whether or not it is
    /// on or future-only.
    public var matchCount: Int
    /// Stored transactions whose Category, Tags, merchant name or exclusion
    /// would change on saving.
    public var changeCount: Int
    /// A sample of those changes, newest first.
    public var changes: [RulePreviewChange]
    /// Matches where a Rule higher up already wins: it sets the Category
    /// first (when the draft sets one) or Stops before the draft runs.
    public var higherRuleWinsCount: Int
    /// Matches that keep the Category the user set by hand (when the draft
    /// sets one and nothing above wins).
    public var setByHandCount: Int
}

/// One transaction the draft would change.
public struct RulePreviewChange: Identifiable, Hashable, Sendable {
    public var transactionID: String
    public var date: CalendarDate
    public var rawDescription: String
    /// Signed CAD cents: positive is money going out.
    public var amountCents: Int
    public var before: SortingResult
    public var after: SortingResult

    public var id: String { transactionID }
}

/// What the Rules and hand edits make of one transaction, as the
/// Transactions list shows it.
public struct SortingResult: Hashable, Sendable {
    public var category: Category
    /// Alphabetical.
    public var tags: [String]
    public var merchantName: String
    /// Nil unless Excluded.
    public var exclusion: ExclusionReason?

    public init(category: Category, tags: [String], merchantName: String, exclusion: ExclusionReason?) {
        self.category = category
        self.tags = tags.sorted()
        self.merchantName = merchantName
        self.exclusion = exclusion
    }
}

extension LoonieTracker {
    /// A dry run of `draft`: as a new Rule at the top, or in place of the
    /// Rule `id`. It runs the same Rules engine over the same Rule list that
    /// saving (`addRule`, `updateRule`) would, and compares with what the
    /// current Rules give, so the preview and the save can't disagree.
    /// Nothing is stored. `sampleSize` limits `changes`, not the counts.
    public func previewRule(_ draft: RuleDraft, replacing id: String? = nil, sampleSize: Int = 6) throws -> RulePreview {
        try database.read { db in
            let current = try Self.loadRules(db)
            let (proposed, draftRule) = try Self.rules(with: draft, replacing: id, in: db)

            // To tell what the draft matches and what beats it, look at it as
            // if it were on and applied to every Statement, in its place.
            var probe = draftRule
            probe.isEnabled = true
            probe.appliesFromStatementImport = nil
            let alone = RulesEngine(rules: [probe])
            let ranked = RulesEngine(rules: proposed.map { $0.id == probe.id ? probe : $0 })
            let before = RulesEngine(rules: current)
            let after = RulesEngine(rules: proposed)

            let categories = Dictionary(uniqueKeysWithValues: try Row.fetchAll(db, sql: "SELECT * FROM categories").map { (Category(row: $0).id, Category(row: $0)) })
            let result = { (outcome: RulesOutcome) in
                SortingResult(
                    category: categories[outcome.categoryID] ?? categories[Category.uncategorizedID]!,
                    tags: outcome.tags, merchantName: outcome.merchantName, exclusion: outcome.exclusion?.reason
                )
            }

            var preview = RulePreview(matchCount: 0, changeCount: 0, changes: [], higherRuleWinsCount: 0, setByHandCount: 0)
            var changes: [RulePreviewChange] = []
            for row in try Self.ruleInputRows(in: db) {
                let subject = Self.ruleSubject(row)
                let hand = Self.handEdits(row)

                if !alone.outcome(for: subject).matchedRuleIDs.isEmpty {
                    preview.matchCount += 1
                    let rulesOnly = ranked.outcome(for: subject)
                    let setsCategory = probe.actions.categoryID != nil
                    if !rulesOnly.matchedRuleIDs.contains(probe.id) || (setsCategory && rulesOnly.categoryRuleID != probe.id) {
                        preview.higherRuleWinsCount += 1
                    } else if setsCategory && hand.categoryID != nil {
                        preview.setByHandCount += 1
                    }
                }

                let was = result(before.outcome(for: subject, handEdits: hand))
                let will = result(after.outcome(for: subject, handEdits: hand))
                if was != will {
                    changes.append(RulePreviewChange(
                        transactionID: row["id"], date: subject.date, rawDescription: subject.rawDescription,
                        amountCents: subject.amountCents, before: was, after: will
                    ))
                }
            }
            preview.changeCount = changes.count
            preview.changes = changes
                .sorted { ($0.date, $0.transactionID) > ($1.date, $1.transactionID) }
                .prefix(max(sampleSize, 0))
                .map { $0 }
            return preview
        }
    }
}
