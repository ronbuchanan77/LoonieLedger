import Foundation
import LoonieCore

/// "Do the same for every <merchant>?": offered after the user sets one
/// transaction's Category by hand.
struct TeachingOffer: Identifiable {
    let id = UUID()
    /// The cleaned merchant name the Rule would match.
    var merchantName: String
    var categoryName: String
    /// The Rule to open in the editor if the user accepts.
    var draft: RuleDraft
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

    // MARK: Do the same for every <merchant>?

    /// Sets one transaction's Category by hand (the row picker and the
    /// details panel), then offers to make a Rule of it. Moving a
    /// transaction to Uncategorized offers nothing.
    func setCategoryByHand(_ categoryID: String, forTransaction id: String) {
        teachingOffer = nil
        guard setCategory(categoryID, for: [id]), categoryID != LoonieCore.Category.uncategorizedID,
              let draft = try? tracker?.ruleDraft(fromTransaction: id),
              case .merchantName(.isAnyOf(let names)) = draft.conditions.first, let merchant = names.first,
              let category = categories.first(where: { $0.id == categoryID }) else { return }
        teachingOffer = TeachingOffer(merchantName: merchant, categoryName: category.name, draft: draft)
    }

    /// Accepts the offer: opens the filled-in Rule in the editor.
    func acceptTeachingOffer() {
        guard let offer = teachingOffer else { return }
        teachingOffer = nil
        openNewRuleEditor(offer.draft)
    }

    /// "Just this one".
    func dismissTeachingOffer() {
        teachingOffer = nil
    }
}
