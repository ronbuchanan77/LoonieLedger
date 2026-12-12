import Foundation
import LoonieCore

/// Offered after every hand Category change: add the merchants to the
/// Category's own Rule (such as "Transit merchants") so future Statements
/// put them there too. Once done, it says what changed and offers Undo.
struct TeachingOffer: Identifiable {
    enum Stage: Equatable {
        case offered
        case done(CategoryRuleChange)
    }

    let id = UUID()
    /// The cleaned merchant names, as Rules see them, in the order seen.
    var merchantNames: [String]
    var categoryID: String
    var categoryName: String
    /// The Rule they would be added to; nil if the Category has none yet.
    var categoryRuleName: String?
    /// Rules that had set the old Category (offered for editing only when
    /// the transactions were moved to Uncategorized).
    var previousRules: [RuleReference]
    /// How many transactions were moved.
    var count: Int
    var stage: Stage = .offered

    var movedToUncategorized: Bool { categoryID == LoonieCore.Category.uncategorizedID }
}

extension AppModel {
    // MARK: Create a Rule from a transaction or merchant

    /// "Create a Rule from this…": opens the Rule editor on a new Rule
    /// filled in with the transaction's merchant and Category.
    func createRule(fromTransaction id: String) {
        guard let draft = startRule({ try $0.ruleDraft(fromTransaction: id) }) else { return }
        openNewRuleEditor(draft)
    }

    /// Create Rule… on a merchant no Rule matches, filled in the same way.
    func createRule(forMerchant merchantName: String) {
        guard let draft = startRule({ try $0.ruleDraft(forMerchant: merchantName) }) else { return }
        openNewRuleEditor(draft)
    }

    private func startRule(_ make: (LoonieTracker) throws -> RuleDraft) -> RuleDraft? {
        var draft: RuleDraft?
        edit("Couldn't start a Rule") { draft = try make($0) }
        return draft
    }

    // MARK: Teach the Category's Rule

    /// Sets the Category by hand on every transaction in `ids` (the row
    /// pickers, the details panel, Set Category, the Spend screen), then
    /// offers to add their merchants to the Category's Rule.
    func setCategoryByHand(_ categoryID: String, for ids: [String]) {
        teachingOffer = nil
        let before = transactions.filter { ids.contains($0.id) }
        guard !ids.isEmpty, setCategory(categoryID, for: ids),
              let category = categories.first(where: { $0.id == categoryID }) else { return }

        var previousRules: [RuleReference] = []
        for item in before {
            if case .rule(let rule) = item.categorySource, item.category.id != categoryID,
               !previousRules.contains(rule) {
                previousRules.append(rule)
            }
        }
        var merchants: [String] = []
        for id in ids {
            guard let draft = try? tracker?.ruleDraft(fromTransaction: id),
                  case .merchantName(.isAnyOf(let names)) = draft.conditions.first else { continue }
            for name in names where !merchants.contains(name) { merchants.append(name) }
        }

        let offer = TeachingOffer(
            merchantNames: merchants, categoryID: categoryID, categoryName: category.name,
            categoryRuleName: (try? tracker?.merchantRule(forCategory: categoryID))??.name,
            previousRules: previousRules, count: ids.count
        )
        if offer.movedToUncategorized ? previousRules.isEmpty : merchants.isEmpty { return }
        teachingOffer = offer
    }

    /// Adds the merchants to the Category's Rule (or makes one), then says
    /// what changed, with Undo.
    func acceptTeachingOffer() {
        guard var offer = teachingOffer, offer.stage == .offered else { return }
        var change: CategoryRuleChange?
        edit("Couldn't change the Rules") { change = try $0.sendMerchants(offer.merchantNames, toCategory: offer.categoryID) }
        guard let change else { return }
        offer.stage = .done(change)
        teachingOffer = offer
    }

    /// Undo after `acceptTeachingOffer()`.
    func undoTeaching() {
        guard let offer = teachingOffer, case .done(let change) = offer.stage else { return }
        teachingOffer = nil
        edit("Couldn't undo the Rule change") { try $0.undo(change) }
    }

    /// Opens a Rule in the editor (the one just changed, or one that had set
    /// the old Category).
    func openRule(_ reference: RuleReference) {
        guard let rule = (try? tracker?.rules())?.first(where: { $0.id == reference.id }) else { return }
        teachingOffer = nil
        openRuleEditor(for: rule)
    }

    /// "Just this one", or closing the bar.
    func dismissTeachingOffer() {
        teachingOffer = nil
    }
}
