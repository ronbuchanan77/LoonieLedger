import Foundation
import StatementReader

/// What the Rules can see of one transaction.
struct RuleSubject: Hashable, Sendable {
    /// The cleaned merchant name, before any rename.
    var merchantName: String
    var rawDescription: String
    var amountCents: Int
    var kind: TransactionKind
    var accountID: String
    var date: CalendarDate
    /// When its Statement was imported, in import order.
    var statementImportSequence: Int
}

/// What the user set by hand on one transaction. Stored apart from what the
/// Rules say, so re-running Rules never overwrites it and "Go back to what the
/// Rules say" only has to clear it.
struct HandEdits: Hashable, Sendable {
    var categoryID: String?
    var merchantName: String?
    var tagsAdded: [String] = []
    var tagsRemoved: [String] = []
    var exclusion: HandExclusion?
    /// The user put back a transaction a Rule Excluded.
    var isPutBack = false

    static let none = HandEdits()
}

struct HandExclusion: Hashable, Sendable {
    var reason: ExclusionReason
    var note: String?
}

/// What one transaction ends up as.
struct RulesOutcome: Hashable, Sendable {
    var categoryID: String
    /// The Rule that set the Category; nil when set by hand or no Rule did.
    var categoryRuleID: String?
    var isCategorySetByHand: Bool
    /// Every Rule that matched, top to bottom.
    var matchedRuleIDs: [String]
    var tags: [String]
    var merchantName: String
    var exclusion: OutcomeExclusion?
}

struct OutcomeExclusion: Hashable, Sendable {
    var reason: ExclusionReason
    var note: String?
    /// Nil when Excluded by hand.
    var ruleID: String?
}

/// The Rules engine: one pass of the Rules over one transaction, then the
/// hand edits on top. It is pure, so import, re-runs and the dry-run preview
/// all use this one implementation and can't disagree.
///
/// ```
/// for rule in rules (top to bottom):
///   (a Rule edited as "future Statements only" runs as its version from when the Statement was imported)
///   skip if rule is off, or "future Statements only" and the Statement was imported before it
///   skip unless conditions match (all / any)
///   record rule as matched
///   category: first rule that sets one wins; tags: union; rename, exclude: first wins
///   if rule.stop: end the pass
/// category = hand-set ?? rule category ?? Uncategorized
/// tags     = (rule tags ∪ tags added by hand) − tags removed by hand
/// excluded = hand exclusion ?? (rule exclusion unless put back by hand)
/// ```
struct RulesEngine {
    private let rules: [PreparedRule]

    /// `rules` in list order, top first. A Rule's earlier versions run in its
    /// place, each only for the Statements imported while it was the Rule.
    init(rules: [Rule]) {
        self.rules = rules.flatMap { rule in
            rule.earlierVersions.map { version in
                var old = rule
                old.match = version.match
                old.conditions = version.conditions
                old.actions = version.actions
                old.stopsProcessing = version.stopsProcessing
                old.appliesFromStatementImport = version.appliesFromStatementImport
                return PreparedRule(old, until: version.appliesUntilStatementImport)
            } + [PreparedRule(rule, until: nil)]
        }
    }

    func outcome(for subject: RuleSubject, handEdits: HandEdits = .none) -> RulesOutcome {
        var categoryID: String?
        var categoryRuleID: String?
        var tags: [String] = []
        var rename: String?
        var exclusion: OutcomeExclusion?
        var matched: [String] = []

        for prepared in rules where prepared.applies(to: subject) {
            let rule = prepared.rule
            matched.append(rule.id)
            if categoryID == nil, let category = rule.actions.categoryID {
                categoryID = category
                categoryRuleID = rule.id
            }
            tags.append(contentsOf: rule.actions.addTags.filter { !tags.contains($0) })
            if rename == nil { rename = rule.actions.renameMerchantTo }
            if exclusion == nil, let reason = rule.actions.exclude {
                exclusion = OutcomeExclusion(reason: reason, note: nil, ruleID: rule.id)
            }
            if rule.stopsProcessing { break }
        }

        let finalTags = (tags + handEdits.tagsAdded.filter { !tags.contains($0) })
            .filter { !handEdits.tagsRemoved.contains($0) }
        let finalExclusion = handEdits.exclusion.map { OutcomeExclusion(reason: $0.reason, note: $0.note, ruleID: nil) }
            ?? (handEdits.isPutBack ? nil : exclusion)

        return RulesOutcome(
            categoryID: handEdits.categoryID ?? categoryID ?? Category.uncategorizedID,
            categoryRuleID: handEdits.categoryID == nil ? categoryRuleID : nil,
            isCategorySetByHand: handEdits.categoryID != nil,
            matchedRuleIDs: matched,
            tags: finalTags,
            merchantName: handEdits.merchantName ?? rename ?? subject.merchantName,
            exclusion: finalExclusion
        )
    }
}

/// A Rule with its patterns compiled once per run rather than per transaction.
private struct PreparedRule {
    let rule: Rule
    /// Statements imported from this one on are left to a later version.
    private let until: Int?
    private let patterns: [String: NSRegularExpression]

    init(_ rule: Rule, until: Int?) {
        self.rule = rule
        self.until = until
        var patterns: [String: NSRegularExpression] = [:]
        for condition in rule.conditions {
            switch condition {
            case .merchantName(.matchesPattern(let pattern)), .rawDescription(.matchesPattern(let pattern)):
                patterns[pattern] = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
            default:
                break
            }
        }
        self.patterns = patterns
    }

    func applies(to subject: RuleSubject) -> Bool {
        guard rule.isEnabled else { return false }
        if let from = rule.appliesFromStatementImport, subject.statementImportSequence < from { return false }
        if let until, subject.statementImportSequence >= until { return false }
        guard !rule.conditions.isEmpty else { return false }
        switch rule.match {
        case .all: return rule.conditions.allSatisfy { matches($0, subject) }
        case .any: return rule.conditions.contains { matches($0, subject) }
        }
    }

    private func matches(_ condition: RuleCondition, _ subject: RuleSubject) -> Bool {
        switch condition {
        case .merchantName(let match): matches(match, subject.merchantName)
        case .rawDescription(let match): matches(match, subject.rawDescription)
        case .amount(let match): Self.matches(match, abs(subject.amountCents))
        case .account(let ids): ids.contains(subject.accountID)
        case .dayOfWeek(let match): Self.isWeekend(subject.date) == (match == .weekend)
        case .kind(let kinds): kinds.contains(subject.kind)
        }
    }

    private func matches(_ match: TextMatch, _ text: String) -> Bool {
        let folded = Self.fold(text)
        switch match {
        case .isAnyOf(let values): return values.contains { Self.fold($0) == folded }
        case .contains(let values): return values.contains { !$0.isEmpty && folded.contains(Self.fold($0)) }
        case .startsWith(let values): return values.contains { !$0.isEmpty && folded.hasPrefix(Self.fold($0)) }
        case .matchesPattern(let pattern):
            guard let regex = patterns[pattern] ?? nil else { return false }
            return regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
        }
    }

    private static func matches(_ match: AmountMatch, _ cents: Int) -> Bool {
        switch match {
        case .exactly(let value): cents == value
        case .over(let value): cents > value
        case .under(let value): cents < value
        case .between(let low, let high): min(low, high) <= cents && cents <= max(low, high)
        }
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespaces)
    }

    private static func isWeekend(_ date: CalendarDate) -> Bool {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let components = DateComponents(year: date.year, month: date.month, day: date.day)
        guard let day = calendar.date(from: components) else { return false }
        let weekday = calendar.component(.weekday, from: day)  // 1 = Sunday … 7 = Saturday
        return weekday == 1 || weekday == 7
    }
}
