import StatementReader

/// An instruction that sorts the transactions it matches: sets a Category,
/// adds Tags, shows the merchant under another name or Excludes it.
///
/// Rules run top to bottom (see `RulesEngine`). Starter Rules are ordinary
/// Rules the app added on first launch; `starterKey` lets the app tell which
/// Starter Rules the user has deleted.
public struct Rule: Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var match: RuleMatch
    public var conditions: [RuleCondition]
    public var actions: RuleActions
    /// Rules further down don't run for what this Rule matches.
    public var stopsProcessing: Bool
    /// A Rule that is off is skipped, as if deleted.
    public var isEnabled: Bool
    public var isStarter: Bool
    /// Stable across launches and app versions; nil for the user's own Rules.
    public var starterKey: String?
    /// Nil: every Statement. Otherwise only Statements whose import sequence
    /// is at least this, i.e. imported after the Rule was saved.
    var appliesFromStatementImport: Int?
    /// What the Rule was before edits saved as "future Statements only",
    /// oldest first. Each still sorts the Statements imported while it was
    /// the Rule, so those edits leave history alone.
    var earlierVersions: [RuleVersion] = []

    public var appliesTo: RuleScope {
        appliesFromStatementImport == nil ? .allStatements : .futureStatementsOnly
    }

    /// Who this Rule is, for explaining a result.
    public var reference: RuleReference { RuleReference(id: id, name: name) }
}

/// A Rule as it was before an edit saved as "future Statements only". It
/// sorts the Statements imported from `appliesFromStatementImport` (nil: from
/// the start) up to, not including, `appliesUntilStatementImport`. Whether it
/// is on, and its name, follow the Rule.
struct RuleVersion: Hashable, Sendable {
    var match: RuleMatch
    var conditions: [RuleCondition]
    var actions: RuleActions
    var stopsProcessing: Bool
    var appliesFromStatementImport: Int?
    var appliesUntilStatementImport: Int

    /// What `rule` is now, kept for the Statements imported before `cutoff`.
    init(keeping rule: Rule, until cutoff: Int) {
        match = rule.match
        conditions = rule.conditions
        actions = rule.actions
        stopsProcessing = rule.stopsProcessing
        appliesFromStatementImport = rule.appliesFromStatementImport
        appliesUntilStatementImport = cutoff
    }

    init(match: RuleMatch, conditions: [RuleCondition], actions: RuleActions, stopsProcessing: Bool,
         appliesFromStatementImport: Int?, appliesUntilStatementImport: Int) {
        self.match = match
        self.conditions = conditions
        self.actions = actions
        self.stopsProcessing = stopsProcessing
        self.appliesFromStatementImport = appliesFromStatementImport
        self.appliesUntilStatementImport = appliesUntilStatementImport
    }
}

/// A new Rule, before it is saved.
public struct RuleDraft: Hashable, Sendable {
    public var name: String
    public var match: RuleMatch
    public var conditions: [RuleCondition]
    public var actions: RuleActions
    public var stopsProcessing: Bool
    public var isEnabled: Bool
    public var appliesTo: RuleScope

    public init(
        name: String,
        match: RuleMatch = .all,
        conditions: [RuleCondition],
        actions: RuleActions,
        stopsProcessing: Bool = false,
        isEnabled: Bool = true,
        appliesTo: RuleScope = .allStatements
    ) {
        self.name = name
        self.match = match
        self.conditions = conditions
        self.actions = actions
        self.stopsProcessing = stopsProcessing
        self.isEnabled = isEnabled
        self.appliesTo = appliesTo
    }
}

/// Whether a Rule needs all of its conditions or any one of them.
public enum RuleMatch: String, Hashable, Sendable {
    case all
    case any
}

/// Which transactions a Rule may touch.
public enum RuleScope: Hashable, Sendable {
    /// Transactions already imported and every future Statement.
    case allStatements
    /// Only Statements imported after the Rule was saved; history is left alone.
    case futureStatementsOnly
}

/// One test a transaction must pass for a Rule to match it.
public enum RuleCondition: Hashable, Sendable {
    /// The cleaned merchant name (before any Rule renames it).
    case merchantName(TextMatch)
    /// The description exactly as the bank printed it.
    case rawDescription(TextMatch)
    /// The size of the amount in CAD cents, so a Refund matches like its purchase.
    case amount(AmountMatch)
    /// Account ids.
    case account(isAnyOf: [String])
    case dayOfWeek(DayOfWeekMatch)
    /// What the Statement said the transaction is (purchase, card payment, …).
    case kind(isAnyOf: [TransactionKind])
}

/// How a text condition compares. Comparisons ignore case and accents; a list
/// matches when any one of its values does.
public enum TextMatch: Hashable, Sendable {
    case isAnyOf([String])
    case contains([String])
    case startsWith([String])
    /// A regular expression. One that isn't valid matches nothing.
    case matchesPattern(String)
}

/// Amounts in CAD cents. `between` includes both ends.
public enum AmountMatch: Hashable, Sendable {
    case exactly(Int)
    case over(Int)
    case under(Int)
    case between(Int, Int)
}

public enum DayOfWeekMatch: String, Hashable, Sendable {
    /// Monday to Friday.
    case weekday
    /// Saturday and Sunday.
    case weekend
}

/// What a Rule does to the transactions it matches.
public struct RuleActions: Hashable, Sendable {
    public var categoryID: String?
    /// Tag names, cleaned (`#Vacation 2026` → `vacation-2026`).
    public var addTags: [String]
    public var renameMerchantTo: String?
    public var exclude: ExclusionReason?

    public init(categoryID: String? = nil, addTags: [String] = [], renameMerchantTo: String? = nil, exclude: ExclusionReason? = nil) {
        self.categoryID = categoryID
        self.addTags = TagName.cleaned(addTags)
        self.renameMerchantTo = renameMerchantTo
        self.exclude = exclude
    }
}

/// Why a transaction is Excluded.
public enum ExclusionReason: String, Hashable, Sendable, CaseIterable {
    case workExpense = "work"
    case paidBack = "paid_back"
    case notMine = "not_mine"
    case other

    public var title: String {
        switch self {
        case .workExpense: "Work expense"
        case .paidBack: "Paid back by someone else"
        case .notMine: "Not mine"
        case .other: "Other"
        }
    }
}

/// A Rule named in an explanation.
public struct RuleReference: Hashable, Sendable {
    public var id: String
    public var name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}
