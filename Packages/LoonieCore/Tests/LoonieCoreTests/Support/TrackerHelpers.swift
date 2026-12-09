import LoonieCore
import Testing

extension LoonieTracker {
    /// The id of the Category with this name.
    func categoryID(named name: String) throws -> String {
        try #require(try categories().first { $0.name == name }?.id, "No Category named \(name)")
    }

    /// The one listed transaction with this bank description.
    func transaction(_ rawDescription: String) throws -> TransactionListItem {
        let matches = try transactions().filter { $0.rawDescription == rawDescription }
        #expect(matches.count == 1, "Expected one transaction \(rawDescription), found \(matches.count)")
        return try #require(matches.first)
    }

    /// Adds Rules so they end up in the order given, top first (each new
    /// Rule goes to the top of the list), above the Starter Rules.
    @discardableResult
    func addRules(_ drafts: [RuleDraft]) throws -> [Rule] {
        try drafts.reversed().map { try addRule($0) }.reversed()
    }

    /// Imports one chequing Statement holding a purchase per description,
    /// each on its own day in February 2026.
    @discardableResult
    func importPurchases(_ descriptions: [String], file: String = "feb.pdf") throws -> ImportedStatement {
        try #require(try importStatement(Build.statement(descriptions.enumerated().map { index, description in
            Build.purchase("2026-02-\(String(format: "%02d", index % 28 + 1))", description, 1000 + index)
        }), from: Build.file(file)).added)
    }
}

extension RuleDraft {
    /// A Rule matching bank descriptions that contain `text`.
    static func description(contains text: String, name: String? = nil, _ actions: RuleActions,
                            stop: Bool = false, enabled: Bool = true) -> RuleDraft {
        RuleDraft(
            name: name ?? "Contains \(text)",
            conditions: [.rawDescription(.contains([text]))],
            actions: actions,
            stopsProcessing: stop,
            isEnabled: enabled
        )
    }
}
