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
    /// Rule `id`. Inside a savepoint that is always rolled back, it stores
    /// the draft and sorts the stored transactions exactly as saving
    /// (`addRule`, `updateRule`) does, Refunds following their purchases'
    /// exclusions included, and compares with what the current Rules give.
    /// There is one implementation, so the preview and the save can't
    /// disagree. Nothing is kept. `sampleSize` limits `changes`, not the counts.
    public func previewRule(_ draft: RuleDraft, replacing id: String? = nil, sampleSize: Int = 6) throws -> RulePreview {
        try database.write { db in
            var preview = try Self.previewMatches(draft, replacing: id, in: db)

            var changes: [RulePreviewChange] = []
            try db.inSavepoint {
                // Sort with the current Rules first, so "before" comes from
                // the same function as "after".
                try Self.applyRules(in: db)
                let before = Dictionary(uniqueKeysWithValues: try Self.listItems(in: db).map { ($0.id, SortingResult($0)) })
                try Self.storeRule(draft, replacing: id, in: db)
                try Self.applyRules(in: db)
                for item in try Self.listItems(in: db) {
                    let will = SortingResult(item)
                    guard let was = before[item.id], was != will else { continue }
                    changes.append(RulePreviewChange(
                        transactionID: item.id, date: item.date, rawDescription: item.rawDescription,
                        amountCents: item.amountCents, before: was, after: will
                    ))
                }
                return .rollback
            }

            preview.changeCount = changes.count
            preview.changes = changes
                .sorted { ($0.date, $0.transactionID) > ($1.date, $1.transactionID) }
                .prefix(max(sampleSize, 0))
                .map { $0 }
            return preview
        }
    }

    /// The preview's match counts: what the draft matches and what beats it,
    /// looking at it as if it were on and applied to every Statement, in its
    /// place in the Rule list.
    private static func previewMatches(_ draft: RuleDraft, replacing id: String?, in db: Database) throws -> RulePreview {
        let (proposed, draftRule) = try rules(with: draft, replacing: id, in: db)
        var probe = draftRule
        probe.isEnabled = true
        probe.appliesFromStatementImport = nil
        probe.earlierVersions = []
        let alone = RulesEngine(rules: [probe])
        let ranked = RulesEngine(rules: proposed.map { $0.id == probe.id ? probe : $0 })

        var preview = RulePreview(matchCount: 0, changeCount: 0, changes: [], higherRuleWinsCount: 0, setByHandCount: 0)
        for row in try ruleInputRows(in: db) {
            let subject = ruleSubject(row)
            let hand = handEdits(row)

            guard !alone.outcome(for: subject).matchedRuleIDs.isEmpty else { continue }
            preview.matchCount += 1
            let rulesOnly = ranked.outcome(for: subject)
            let setsCategory = probe.actions.categoryID != nil
            if !rulesOnly.matchedRuleIDs.contains(probe.id) || (setsCategory && rulesOnly.categoryRuleID != probe.id) {
                preview.higherRuleWinsCount += 1
            } else if setsCategory && hand.categoryID != nil {
                preview.setByHandCount += 1
            }
        }
        return preview
    }
}

extension SortingResult {
    /// What the Transactions list shows for one transaction.
    init(_ item: TransactionListItem) {
        self.init(category: item.category, tags: item.tags, merchantName: item.merchantName,
                  exclusion: item.exclusion?.reason)
    }
}
