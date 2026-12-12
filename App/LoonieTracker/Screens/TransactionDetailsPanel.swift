import LoonieCore
import SwiftUI

/// One transaction in full: the bank description, its Category and why, its
/// Tags, the Rules that matched in order, and the merchant name and note to
/// edit.
///
/// Tags and Exclude or Put back have their own sections. Create a Rule
/// from this… opens the Rule editor filled in from this transaction.
struct TransactionDetailsPanel: View {
    @Environment(AppModel.self) private var model
    let transaction: TransactionListItem

    @State private var merchantName = ""
    @State private var note = ""
    @FocusState private var focused: Field?

    private enum Field { case merchantName, note }

    var body: some View {
        let why = model.whyCategory(for: transaction)
        Form {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(transaction.amountCents.formattedAsCAD)
                        .font(.title2.bold())
                        .monospacedDigit()
                        .crossedOut(transaction.exclusion != nil)
                    Text("\(transaction.date.formatted) · \(transaction.accountName) ••\(transaction.accountLastFour)")
                        .foregroundStyle(.secondary)
                }
                TextField("Merchant", text: $merchantName, prompt: Text("Merchant name"))
                    .focused($focused, equals: .merchantName)
                    .onSubmit(saveMerchantName)
                if transaction.isMerchantNameSetByHand {
                    Button("Use the name the Rules give it") { model.setMerchantName("", for: transaction.id) }
                        .buttonStyle(.link)
                }
            }

            Section("On the statement") {
                Text(transaction.rawDescription)
                    .font(.system(.body, design: .monospaced))
                    .textSelection(.enabled)
            }

            Section("Category") {
                CategoryPicker(transaction: transaction)
                if let why {
                    Text(why.summary).foregroundStyle(.secondary)
                    if why.source == .setByHand {
                        Button("Go back to what the Rules say (\(why.whatTheRulesSay.category.name))") {
                            model.resetCategory(for: transaction.id)
                        }
                        .buttonStyle(.link)
                    }
                }
                Button("Create a Rule from this…") { model.createRule(fromTransaction: transaction.id) }
                    .help("Sort every \(transaction.merchantName) like this, now and in future Statements")
            }

            Section("Tags") {
                TagEditor(transaction: transaction)
            }
            Section("Spend") {
                if let exclusion = transaction.exclusion {
                    ExclusionLabel(exclusion: exclusion)
                    PutBackButton(transactionID: transaction.id, exclusion: exclusion)
                        .buttonStyle(.link)
                } else {
                    Text("Counted as Spend.").foregroundStyle(.secondary)
                    ExcludeButton(ids: [transaction.id], title: "Exclude from Spend…")
                        .buttonStyle(.link)
                }
            }

            RefundSection(transaction: transaction)

            Section("Rules that matched, in order") {
                if let why, !why.matchedRules.isEmpty {
                    ForEach(Array(why.matchedRules.enumerated()), id: \.offset) { index, rule in
                        Label(rule.name, systemImage: "\(index + 1).circle")
                    }
                } else {
                    Text("No Rule matches").foregroundStyle(.secondary)
                }
            }

            Section("Note") {
                TextField("Note", text: $note, prompt: Text("Add a note"), axis: .vertical)
                    .lineLimit(2...6)
                    .labelsHidden()
                    .focused($focused, equals: .note)
                    .onSubmit(saveNote)
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .onAppear(perform: loadFields)
        .onDisappear {
            if focused == .merchantName { saveMerchantName() }
            if focused == .note { saveNote() }
        }
        .onChange(of: transaction) { loadFields() }
        .onChange(of: focused) { old, _ in
            // Save a field when the user leaves it.
            if old == .merchantName { saveMerchantName() }
            if old == .note { saveNote() }
        }
    }

    private func loadFields() {
        if focused != .merchantName { merchantName = transaction.merchantName }
        if focused != .note { note = transaction.note ?? "" }
    }

    private func saveMerchantName() {
        let trimmed = merchantName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != transaction.merchantName else {
            merchantName = transaction.merchantName
            return
        }
        model.setMerchantName(trimmed, for: transaction.id)
    }

    private func saveNote() {
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed != (transaction.note ?? "") else { return }
        model.setNote(trimmed, for: transaction.id)
    }
}
