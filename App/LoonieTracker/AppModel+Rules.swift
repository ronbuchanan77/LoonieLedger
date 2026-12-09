import Foundation
import LoonieCore

/// What the Rules screen's editor is showing: a draft, and the Rule it
/// edits (nil for a new Rule).
struct RuleEditorRequest: Identifiable {
    let id = UUID()
    var draft: RuleDraft
    /// Nil: saving adds a new Rule at the top of the list.
    var ruleID: String?
    var isStarter = false
}

extension AppModel {
    // MARK: Opening the editor

    /// Opens the Rule editor on the Rules screen with a new Rule pre-filled
    /// from `draft`. "Create a Rule from this…" and the unmatched merchants'
    /// "Create Rule…" (#17) call this with a draft built from a transaction.
    func openNewRuleEditor(_ draft: RuleDraft) {
        ruleEditor = RuleEditorRequest(draft: draft)
        selectedScreen = .rules
    }

    /// Opens the Rule editor on an existing Rule.
    func openRuleEditor(for rule: Rule) {
        ruleEditor = RuleEditorRequest(draft: RuleDraft(rule), ruleID: rule.id, isStarter: rule.isStarter)
        selectedScreen = .rules
    }

    func closeRuleEditor() {
        ruleEditor = nil
    }

    // MARK: Queries

    /// Every Rule in run order, with its summary and match count.
    func ruleList() -> [RuleListItem] {
        _ = transactions
        return (try? tracker?.ruleList()) ?? []
    }

    func deletedStarterRuleCount() -> Int {
        _ = transactions
        return (try? tracker?.deletedStarterRuleCount()) ?? 0
    }

    /// Merchants no Rule matches yet, most transactions first.
    func unmatchedMerchants() -> [UnmatchedMerchant] {
        _ = transactions
        return (try? tracker?.unmatchedMerchants()) ?? []
    }

    func ruleSummary(of draft: RuleDraft) -> RuleSummary? {
        try? tracker?.ruleSummary(of: draft)
    }

    /// The dry run of `draft`, worked out off the main thread.
    func previewRule(_ draft: RuleDraft, replacing ruleID: String?) async -> RulePreview? {
        guard let tracker else { return nil }
        return try? await Task.detached {
            try tracker.previewRule(draft, replacing: ruleID, sampleSize: 8)
        }.value
    }

    // MARK: Commands

    /// Saves the editor's draft (a new Rule goes to the top) and closes the editor.
    func saveRule(_ draft: RuleDraft, editing ruleID: String?) {
        var saved = false
        edit("Couldn't save the Rule") { tracker in
            if let ruleID {
                try tracker.updateRule(id: ruleID, with: draft)
            } else {
                try tracker.addRule(draft)
            }
            saved = true
        }
        if saved { ruleEditor = nil }
    }

    func deleteRule(id: String) {
        edit("Couldn't delete the Rule") { try $0.deleteRule(id: id) }
        if ruleEditor?.ruleID == id { ruleEditor = nil }
    }

    func setRuleEnabled(id: String, _ isEnabled: Bool) {
        edit("Couldn't switch the Rule \(isEnabled ? "on" : "off")") { try $0.setRuleEnabled(id: id, isEnabled) }
    }

    /// Drag to reorder: `ids` is the whole list in its new order, top first.
    func reorderRules(_ ids: [String]) {
        edit("Couldn't reorder the Rules") { try $0.reorderRules(ids) }
    }

    func addBackStarterRules() {
        edit("Couldn't add back the Starter Rules") { try $0.addBackStarterRules() }
    }
}
