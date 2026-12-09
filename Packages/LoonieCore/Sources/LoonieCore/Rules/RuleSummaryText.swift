import Foundation
import GRDB

/// A Rule in plain words: what it matches and what it does.
public struct RuleSummary: Hashable, Sendable {
    /// e.g. "If the merchant starts with “Loblaws” or “No Frills”".
    public var conditions: String
    /// e.g. "Set the Category to Groceries, add #weekly".
    public var actions: String

    public init(conditions: String, actions: String) {
        self.conditions = conditions
        self.actions = actions
    }
}

/// Writes `RuleSummary`s. Category and Account ids are shown by name.
enum RuleSummaryText {
    struct Names {
        var categories: [String: String]
        var accounts: [String: String]

        init(_ db: Database) throws {
            categories = Dictionary(
                try Row.fetchAll(db, sql: "SELECT id, name FROM categories").map { ($0["id"], $0["name"]) },
                uniquingKeysWith: { first, _ in first }
            )
            accounts = Dictionary(
                try Row.fetchAll(db, sql: "SELECT id, name, last_four FROM accounts").map {
                    ($0["id"], "\($0["name"] as String) ••\($0["last_four"] as String)")
                },
                uniquingKeysWith: { first, _ in first }
            )
        }
    }

    static func summary(of draft: RuleDraft, names: Names) -> RuleSummary {
        RuleSummary(conditions: conditions(draft, names), actions: actions(draft, names))
    }

    private static func conditions(_ draft: RuleDraft, _ names: Names) -> String {
        guard !draft.conditions.isEmpty else { return "No conditions, so it matches nothing" }
        let joiner = draft.match == .all ? " and " : " or "
        return "If " + draft.conditions.map { condition($0, names) }.joined(separator: joiner)
    }

    private static func condition(_ condition: RuleCondition, _ names: Names) -> String {
        switch condition {
        case .merchantName(let match): "the merchant \(text(match))"
        case .rawDescription(let match): "the bank description \(text(match))"
        case .amount(.exactly(let cents)): "the amount is exactly \(dollars(cents))"
        case .amount(.over(let cents)): "the amount is over \(dollars(cents))"
        case .amount(.under(let cents)): "the amount is under \(dollars(cents))"
        case .amount(.between(let low, let high)):
            "the amount is between \(dollars(min(low, high))) and \(dollars(max(low, high)))"
        case .account(let ids): "the Account is \(list(ids.map { names.accounts[$0] ?? "an Account no longer here" }))"
        case .dayOfWeek(.weekday): "it is on a weekday"
        case .dayOfWeek(.weekend): "it is on a weekend"
        case .kind(let kinds): "it is a \(list(kinds.map(kindName)))"
        }
    }

    private static func text(_ match: TextMatch) -> String {
        switch match {
        case .isAnyOf(let values): "is \(quotedList(values))"
        case .contains(let values): "contains \(quotedList(values))"
        case .startsWith(let values): "starts with \(quotedList(values))"
        case .matchesPattern(let pattern): "matches the pattern “\(pattern)”"
        }
    }

    private static func actions(_ draft: RuleDraft, _ names: Names) -> String {
        let actions = draft.actions
        var parts: [String] = []
        if let id = actions.categoryID { parts.append("set the Category to \(names.categories[id] ?? id)") }
        if !actions.addTags.isEmpty { parts.append("add " + actions.addTags.map { "#\($0)" }.joined(separator: " ")) }
        if let name = actions.renameMerchantTo { parts.append("show the merchant as “\(name)”") }
        if let reason = actions.exclude { parts.append("Exclude it as \(reason.title)") }
        if draft.stopsProcessing { parts.append(parts.isEmpty ? "stop" : "then stop") }
        guard let first = parts.first else { return "Does nothing" }
        parts[0] = first.prefix(1).uppercased() + first.dropFirst()
        return parts.joined(separator: ", ")
    }

    private static func kindName(_ kind: TransactionKind) -> String {
        switch kind {
        case .purchase: "purchase"
        case .refund: "Refund"
        case .cardPayment: "card payment"
        case .cashBack: "Cash Back"
        }
    }

    /// Up to three values, quoted: “A”, “B” or “C”; more are counted.
    private static func quotedList(_ values: [String]) -> String {
        list(values.map { "“\($0)”" })
    }

    private static func list(_ items: [String], shown: Int = 3) -> String {
        guard items.count > 1 else { return items.first ?? "…" }
        if items.count > shown {
            return items.prefix(shown).joined(separator: ", ") + " or \(items.count - shown) more"
        }
        return items.dropLast().joined(separator: ", ") + " or " + items.last!
    }

    /// Cents as dollars, e.g. 123456 → "$1,234.56". Fixed format so the
    /// summary reads the same everywhere.
    private static func dollars(_ cents: Int) -> String {
        let whole = abs(cents) / 100
        let digits = String(whole)
        var grouped = ""
        for (index, digit) in digits.enumerated() {
            if index > 0, (digits.count - index) % 3 == 0 { grouped.append(",") }
            grouped.append(digit)
        }
        return "\(cents < 0 ? "-" : "")$\(grouped).\(String(format: "%02d", abs(cents) % 100))"
    }
}
