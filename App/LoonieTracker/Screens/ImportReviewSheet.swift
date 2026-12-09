import LoonieCore
import SwiftUI

/// Right after an import: the transactions one Statement added. Tick the
/// ones that aren't your own spending and Exclude them together with one
/// reason and note. Ones already Excluded (by a Rule) show it, with the Rule
/// named, and can't be ticked.
struct ImportReviewSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let statement: ImportedStatement

    @State private var ticked: Set<String> = []
    @State private var isAskingWhy = false

    var body: some View {
        let review = model.importReview(forStatement: statement.statementID)
        let listed = review?.transactions ?? []
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Review \(statement.account.name) ••\(statement.account.lastFour)").font(.title3.bold())
                Text("\(statement.periodStart.formatted) – \(statement.periodEnd.formatted) · "
                     + "\(listed.count) new transaction\(listed.count == 1 ? "" : "s"). "
                     + "Tick any that aren't your own spending, such as work expenses, and Exclude them.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            Divider()
            if listed.isEmpty {
                ContentUnavailableView("Nothing new", systemImage: "checkmark.circle",
                                       description: Text("This import added no transactions."))
            } else {
                List(listed) { transaction in
                    TickableTransactionRow(transaction: transaction, isTicked: tickBinding(transaction))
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

    private func tickBinding(_ transaction: TransactionListItem) -> Binding<Bool> {
        Binding(
            get: { ticked.contains(transaction.id) },
            set: { if $0 { ticked.insert(transaction.id) } else { ticked.remove(transaction.id) } }
        )
    }
}

/// A transaction with a tick box. An Excluded one shows why, and who
/// Excluded it, instead of a usable tick box.
struct TickableTransactionRow: View {
    let transaction: TransactionListItem
    @Binding var isTicked: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Toggle("Tick", isOn: transaction.exclusion == nil ? $isTicked : .constant(false))
                .toggleStyle(.checkbox)
                .labelsHidden()
                .disabled(transaction.exclusion != nil)
            VStack(alignment: .leading, spacing: 3) {
                Text("\(transaction.merchantName) · \(transaction.date.formatted)").fontWeight(.semibold)
                Text("\(transaction.rawDescription) · \(transaction.category.name)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let exclusion = transaction.exclusion { ExclusionLabel(exclusion: exclusion) }
            }
            Spacer(minLength: 8)
            Text(transaction.amountCents.formattedAsCAD)
                .monospacedDigit()
                .crossedOut(transaction.exclusion != nil)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onTapGesture { if transaction.exclusion == nil { isTicked.toggle() } }
    }
}
