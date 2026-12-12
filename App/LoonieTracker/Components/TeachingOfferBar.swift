import LoonieCore
import SwiftUI

/// Shown after every hand Category change: "Add it to the Transit Rule?",
/// then what changed, with Undo.
struct TeachingOfferBar: View {
    @Environment(AppModel.self) private var model
    let offer: TeachingOffer

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: isDone ? "checkmark.circle.fill" : "wand.and.stars").foregroundStyle(.tint)
            Text(message).lineLimit(3).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            buttons
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.accentSoft))
    }

    private var isDone: Bool { if case .done = offer.stage { true } else { false } }

    @ViewBuilder private var buttons: some View {
        switch offer.stage {
        case .offered where offer.movedToUncategorized:
            if offer.previousRules.count == 1, let rule = offer.previousRules.first {
                Button("Edit Rule…") { model.openRule(rule) }
            } else {
                Menu("Edit a Rule") {
                    ForEach(offer.previousRules, id: \.id) { rule in Button(rule.name) { model.openRule(rule) } }
                }
                .fixedSize()
            }
            Button("Close") { model.dismissTeachingOffer() }
        case .offered:
            Button(offer.categoryRuleName.map { "Add to \u{201C}\($0)\u{201D}" } ?? "Make a \(offer.categoryName) Rule") {
                model.acceptTeachingOffer()
            }
            .buttonStyle(.borderedProminent)
            Button(offer.count == 1 ? "Just this one" : "Just these") { model.dismissTeachingOffer() }
        case .done(let change):
            Button("Undo") { model.undoTeaching() }
            Button("Show Rule") { model.openRule(change.rule) }
            Button("Close") { model.dismissTeachingOffer() }
        }
    }

    private var who: String {
        switch offer.merchantNames.count {
        case 0: "\(offer.count) transaction\(offer.count == 1 ? "" : "s")"
        case 1: "**\(offer.merchantNames[0])**"
        default: "**\(offer.merchantNames.count) merchants**"
        }
    }

    private var message: AttributedString {
        let pronoun = offer.merchantNames.count == 1 ? "it" : "them"
        var text: String
        switch offer.stage {
        case .offered where offer.movedToUncategorized:
            let rules = offer.previousRules.count == 1
                ? "the Rule \u{201C}\(offer.previousRules[0].name)\u{201D}"
                : "\(offer.previousRules.count) Rules"
            text = "You moved \(who) to **Uncategorized**. It was put where it was by \(rules); edit it so future Statements don't do the same?"
        case .offered:
            text = "You moved \(who) to **\(offer.categoryName)**. "
            text += offer.categoryRuleName != nil
                ? "Add \(pronoun) to your \(offer.categoryName) Rule so future Statements put \(pronoun) there too?"
                : "\(offer.categoryName) has no Rule yet. Make one, so future Statements put \(pronoun) there too?"
        case .done(let change):
            text = change.isNewRule
                ? "Made the Rule **\(change.rule.name)**. "
                : "Added \(who) to **\(change.rule.name)**. "
            text += "\(change.merchants.count == 1 ? "It goes" : "They go") to \(change.categoryName) now and in future Statements."
        }
        return (try? AttributedString(markdown: text)) ?? AttributedString(text)
    }
}
