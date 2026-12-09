import LoonieCore
import SwiftUI

/// The Rules in the order they run, each with its summary, match count,
/// Starter badge and on/off switch; drag to reorder. Above them, the
/// merchants no Rule matches yet. Selecting a Rule (or New Rule) opens the
/// editor with its live preview beside the list.
struct RulesScreen: View {
    @Environment(AppModel.self) private var model
    @State private var ruleToDelete: Rule?

    var body: some View {
        let rules = model.ruleList()
        let unmatched = model.unmatchedMerchants()
        let missingStarters = model.deletedStarterRuleCount()
        List(selection: selection(rules)) {
            Section {
                Text("Rules sort transactions as each Statement is imported. They run from the top down: the first Rule that sets a Category wins, and Tags from every matching Rule add up. Starter Rules came with the app and are yours to edit, reorder or delete.")
                    .foregroundStyle(.secondary)
                stats
            }
            if !unmatched.isEmpty {
                UnmatchedMerchantsSection(merchants: unmatched)
            }
            Section {
                ForEach(Array(rules.enumerated()), id: \.element.id) { index, item in
                    RuleRow(item: item, position: index + 1)
                        .tag(item.id)
                        .contextMenu {
                            Button("Edit…") { model.openRuleEditor(for: item.rule) }
                            Button(item.rule.isEnabled ? "Switch Off" : "Switch On") {
                                model.setRuleEnabled(id: item.id, !item.rule.isEnabled)
                            }
                            Divider()
                            Button("Delete…", role: .destructive) { ruleToDelete = item.rule }
                        }
                }
                .onMove { offsets, destination in
                    var ids = rules.map(\.id)
                    ids.move(fromOffsets: offsets, toOffset: destination)
                    model.reorderRules(ids)
                }
            } header: {
                Text("\(rules.count) Rule\(rules.count == 1 ? "" : "s"), in the order they run. Drag to reorder.")
            }
        }
        .navigationTitle("Rules")
        .toolbar {
            if missingStarters > 0 {
                ToolbarItem {
                    Button("Add back \(missingStarters) Starter Rule\(missingStarters == 1 ? "" : "s")") {
                        model.addBackStarterRules()
                    }
                    .help("Restores the Starter Rules you deleted, at the bottom. Rules you changed are left alone.")
                }
            }
            ToolbarItem {
                Button {
                    model.openNewRuleEditor(RuleDraft(
                        name: "", conditions: [.merchantName(.contains([""]))], actions: RuleActions()
                    ))
                } label: {
                    Label("New Rule", systemImage: "plus")
                }
                .help("New Rules go at the top of the list")
            }
        }
        .inspector(isPresented: isEditing) {
            Group {
                if let request = model.ruleEditor {
                    RuleEditor(request: request) { ruleToDelete = $0 }
                        .id(request.id)
                }
            }
            .inspectorColumnWidth(min: 360, ideal: 420, max: 560)
        }
        .confirmationDialog(
            "Delete “\(ruleToDelete?.name ?? "")”?",
            isPresented: Binding(get: { ruleToDelete != nil }, set: { if !$0 { ruleToDelete = nil } }),
            presenting: ruleToDelete
        ) { rule in
            Button("Delete", role: .destructive) { model.deleteRule(id: rule.id) }
        } message: { rule in
            Text(rule.isStarter
                ? "Transactions are sorted again without it. You can get it back with Add back Starter Rules."
                : "Transactions are sorted again without it.")
        }
    }

    /// The selected row is the Rule open in the editor.
    private func selection(_ rules: [RuleListItem]) -> Binding<String?> {
        Binding(
            get: { model.ruleEditor?.ruleID },
            set: { id in
                guard let id, id != model.ruleEditor?.ruleID,
                      let rule = rules.first(where: { $0.id == id })?.rule else { return }
                model.openRuleEditor(for: rule)
            }
        )
    }

    private var isEditing: Binding<Bool> {
        Binding(get: { model.ruleEditor != nil }, set: { if !$0 { model.closeRuleEditor() } })
    }

    private var stats: some View {
        let all = model.transactions
        let byRule = all.filter { if case .rule = $0.categorySource { true } else { false } }.count
        let byHand = all.filter { $0.categorySource == .setByHand }.count
        let uncategorized = all.filter { $0.category.id == LoonieCore.Category.uncategorizedID }.count
        return HStack(spacing: 24) {
            Stat(title: "Categorized by a Rule", value: "\(byRule) of \(all.count)")
            Stat(title: "Categorized by you", value: "\(byHand)")
            Stat(title: "Uncategorized", value: "\(uncategorized)", isAttention: uncategorized > 0)
        }
        .padding(.vertical, 4)
    }
}

private struct Stat: View {
    let title: String
    let value: String
    var isAttention = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title3.bold()).monospacedDigit()
                .foregroundStyle(isAttention ? Color.orange : Color.primary)
        }
    }
}

/// One Rule in the list.
private struct RuleRow: View {
    @Environment(AppModel.self) private var model
    let item: RuleListItem
    let position: Int

    var body: some View {
        let rule = item.rule
        HStack(alignment: .top, spacing: 10) {
            Toggle("On", isOn: Binding(get: { rule.isEnabled }, set: { model.setRuleEnabled(id: rule.id, $0) }))
                .toggleStyle(.switch)
                .controlSize(.mini)
                .labelsHidden()
                .help(rule.isEnabled ? "On: switch off to skip this Rule" : "Off: switch on to run this Rule")
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text("\(position).").foregroundStyle(.secondary).monospacedDigit()
                    Text(rule.name).fontWeight(.semibold)
                    if rule.isStarter { Badge("Starter") }
                    if !rule.isEnabled { Badge("Off") }
                    if rule.appliesTo == .futureStatementsOnly { Badge("New Statements only") }
                }
                Text(item.summary.conditions).font(.caption).foregroundStyle(.secondary)
                Text("→ \(item.summary.actions)").font(.caption)
            }
            .opacity(rule.isEnabled ? 1 : 0.55)
            Spacer(minLength: 8)
            Text("\(item.matchCount) match\(item.matchCount == 1 ? "" : "es")")
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .padding(.vertical, 3)
    }
}

struct Badge: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.caption2.weight(.medium))
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(.quaternary, in: Capsule())
    }
}

/// The merchants no Rule matches yet, with their transaction count and Spend.
private struct UnmatchedMerchantsSection: View {
    let merchants: [UnmatchedMerchant]
    @State private var isShowingAll = false

    private let shownAtFirst = 8

    var body: some View {
        Section {
            ForEach(isShowingAll ? merchants : Array(merchants.prefix(shownAtFirst))) { merchant in
                HStack {
                    Text(merchant.merchantName).fontWeight(.semibold)
                    Spacer()
                    Text("\(merchant.transactionCount) transaction\(merchant.transactionCount == 1 ? "" : "s") · \(merchant.spendCents.formattedAsCAD)")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    // #17 adds a "Create Rule…" button here:
                    // model.openNewRuleEditor(<draft pre-filled from merchant.merchantName /
                    // merchant.exampleTransactionID>).
                }
            }
            if merchants.count > shownAtFirst {
                Button(isShowingAll ? "Show fewer" : "Show all \(merchants.count)") { isShowingAll.toggle() }
                    .buttonStyle(.link)
            }
        } header: {
            Text("No Rule matches these merchants yet")
        } footer: {
            Text("Make a Rule once and every future Statement is sorted for you.")
        }
    }
}
