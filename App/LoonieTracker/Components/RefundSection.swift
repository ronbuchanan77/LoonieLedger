import LoonieCore
import SwiftUI

/// The details panel's Refund section: a Refund's match, or a purchase's
/// Refunds ("Refunded $200 on Apr 3"), with Change match and Not a refund
/// for this on either side. Nothing for other transactions.
struct RefundSection: View {
    @Environment(AppModel.self) private var model
    let transaction: TransactionListItem

    var body: some View {
        switch model.refundStatus(for: transaction.id) {
        case .matched(let purchase):
            Section("Refund") {
                Text("Matched to \(purchase.merchantName), \(purchase.amountCents.formattedAsCAD) on \(purchase.date.formatted)")
                Text(purchase.isSetByHand
                     ? "Matched by you. Counts in the purchase's month and Category."
                     : "Counts in the purchase's month and Category.")
                    .foregroundStyle(.secondary)
                if case .purchase = transaction.exclusion?.by {
                    Text("Excluded with the purchase, so it doesn't lower Spend.")
                        .foregroundStyle(.secondary)
                }
                RefundMatchActions(refundID: transaction.id, isMatched: true)
            }
        case .unmatched:
            Section("Refund") {
                Label("Unmatched Refund", systemImage: "exclamationmark.circle")
                    .foregroundStyle(Theme.warn)
                Text("No purchase found for it, so it lowers Spend in its own month and Category.")
                    .foregroundStyle(.secondary)
                RefundMatchActions(refundID: transaction.id, isMatched: false)
                Button("Leave it unmatched") { model.unmatchRefund(transaction.id) }
                    .buttonStyle(.link)
                    .help("Takes it off the Unmatched Refunds to-do")
            }
        case .unmatchedByHand:
            Section("Refund") {
                Text("Not matched to a purchase, by you. It lowers Spend in its own month and Category.")
                    .foregroundStyle(.secondary)
                RefundMatchActions(refundID: transaction.id, isMatched: false)
            }
        case .refunded(let refunds):
            Section("Refunds") {
                ForEach(refunds, id: \.transactionID) { refund in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(refund.refundedSummary)
                        RefundMatchActions(refundID: refund.transactionID, isMatched: true)
                    }
                }
            }
        case nil:
            EmptyView()
        }
    }
}

/// Change match (pick another purchase) and Not a refund for this, for one Refund.
private struct RefundMatchActions: View {
    @Environment(AppModel.self) private var model
    let refundID: String
    let isMatched: Bool

    var body: some View {
        HStack {
            Menu(isMatched ? "Change match" : "Match to a purchase") {
                let candidates = model.refundMatchCandidates(for: refundID)
                if candidates.isEmpty {
                    Text("No purchase on this card is large enough")
                }
                ForEach(candidates) { purchase in
                    Button("\(purchase.date.formatted) · \(purchase.merchantName) · \(purchase.amountCents.formattedAsCAD)") {
                        model.matchRefund(refundID, toPurchase: purchase.id)
                    }
                }
            }
            .fixedSize()
            if isMatched {
                Button("Not a refund for this") { model.unmatchRefund(refundID) }
                    .buttonStyle(.link)
            }
        }
    }
}
