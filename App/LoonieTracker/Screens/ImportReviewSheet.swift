import LoonieCore
import SwiftUI

/// Right after an import: the transactions it added, grouped by Statement
/// (one group per added Statement in a multi-file import). Tick the ones
/// that aren't your own spending and Exclude them together with one reason
/// and note. Ones already Excluded (by a Rule) show it, with the Rule named,
/// and can't be ticked. Each one's Category can be changed (or a new
/// Category added) right here.
struct ImportReviewSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let statements: [ImportedStatement]

    @State private var ticked: Set<String> = []
    @State private var isAskingWhy = false

    var body: some View {
        let reviews = model.importReviews(forStatements: statements.map(\.statementID))
        let count = reviews.reduce(0) { $0 + $1.transactions.count }
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.title3.bold())
                Text(subtitle(count: count, groups: reviews.count)
                     + "Set or add a Category for any that need one. Tick any that aren't your own spending, such as work expenses, and Exclude them.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            if let offer = model.teachingOffer {
                TeachingOfferBar(offer: offer).padding([.horizontal, .bottom], 12)
            }
            Divider()
            if count == 0 {
                ContentUnavailableView("Nothing new", systemImage: "checkmark.circle",
                                       description: Text("This import added no transactions."))
            } else if reviews.count == 1, let review = reviews.first {
                List(review.transactions) { transaction in
                    TickableTransactionRow(transaction: transaction, isTicked: tickBinding(transaction), canSetCategory: true)
                }
            } else {
                List {
                    ForEach(reviews, id: \.statementID) { review in
                        Section(header(for: review)) {
                            ForEach(review.transactions) { transaction in
                                TickableTransactionRow(transaction: transaction, isTicked: tickBinding(transaction), canSetCategory: true)
                            }
                        }
                    }
                }
            }
            Divider()
            HStack {
                if ticked.isEmpty {
                    Text("Nothing ticked").foregroundStyle(.secondary)
                } else {
                    Text("\(ticked.count) ticked")
                }
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(ticked.count > 1 ? "Exclude \(ticked.count)…" : "Exclude…") { isAskingWhy = true }
                    .disabled(ticked.isEmpty)
                    .popover(isPresented: $isAskingWhy, arrowEdge: .top) {
                        ExcludeForm(count: ticked.count) { reason, note in
                            model.exclude(Array(ticked), reason: reason, note: note)
                            ticked = []
                            isAskingWhy = false
                        } cancel: {
                            isAskingWhy = false
                        }
                    }
            }
            .padding(12)
        }
        .frame(minWidth: 560, idealWidth: 640, minHeight: 420, idealHeight: 520)
    }

    private var title: String {
        if statements.count == 1, let statement = statements.first {
            "Review \(statement.account.name) ••\(statement.account.lastFour)"
        } else {
            "Review \(statements.count) Statements"
        }
    }

    private func subtitle(count: Int, groups: Int) -> String {
        let transactions = "\(count) new transaction\(count == 1 ? "" : "s")"
        if statements.count == 1, let statement = statements.first {
            return "\(statement.periodStart.formatted) – \(statement.periodEnd.formatted) · \(transactions). "
        }
        return "\(transactions) from \(groups) Statement\(groups == 1 ? "" : "s"). "
    }

    private func header(for review: ImportReview) -> String {
        guard let statement = statements.first(where: { $0.statementID == review.statementID }) else { return "" }
        return "\(statement.account.name) ••\(statement.account.lastFour) · "
            + "\(statement.periodStart.formatted) – \(statement.periodEnd.formatted)"
    }

    private func tickBinding(_ transaction: TransactionListItem) -> Binding<Bool> {
        Binding(
            get: { ticked.contains(transaction.id) },
            set: { if $0 { ticked.insert(transaction.id) } else { ticked.remove(transaction.id) } }
        )
    }
}

/// A transaction with a tick box. An Excluded one shows why, and who
/// Excluded it, instead of a usable tick box. With `canSetCategory`, its
/// Category is a picker instead of plain text.
struct TickableTransactionRow: View {
    @Environment(AppModel.self) private var model
    let transaction: TransactionListItem
    @Binding var isTicked: Bool
    var canSetCategory = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Toggle("Tick", isOn: transaction.exclusion == nil ? $isTicked : .constant(false))
                .toggleStyle(.checkbox)
                .labelsHidden()
                .disabled(transaction.exclusion != nil)
            VStack(alignment: .leading, spacing: 3) {
                Text("\(transaction.merchantName) · \(transaction.date.formatted)").fontWeight(.semibold)
                Text(canSetCategory ? transaction.rawDescription : "\(transaction.rawDescription) · \(transaction.category.name)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let exclusion = transaction.exclusion { ExclusionLabel(exclusion: exclusion) }
            }
            Spacer(minLength: 8)
            if canSetCategory {
                CategoryPicker(transaction: transaction)
                    .environment(model)
                    .frame(width: 160)
            }
            Text(transaction.amountCents.formattedAsCAD)
                .monospacedDigit()
                .crossedOut(transaction.exclusion != nil)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onTapGesture { if transaction.exclusion == nil { isTicked.toggle() } }
    }
}
