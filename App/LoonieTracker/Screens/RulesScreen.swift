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
        HStack(spacing: 0) {
        VStack(alignment: .leading, spacing: Theme.sectionSpacing) {
            PageHeader(title: "Rules") {
                if missingStarters > 0 {
                    Button("Add back \(missingStarters) Starter Rule\(missingStarters == 1 ? "" : "s")") {
                        model.addBackStarterRules()
                    }
                    .controlSize(.large)
                    .help("Restores the Starter Rules you deleted, at the bottom. Rules you changed are left alone.")
                }
                Button {
                    model.openNewRuleEditor(RuleDraft(
                        name: "", conditions: [.merchantName(.contains([""]))], actions: RuleActions()
                    ))
                } label: {
                    Label("New Rule", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .help("New Rules go at the top of the list")
            }
            Text("Rules sort transactions as each Statement is imported. They run from the top down: the first Rule that sets a Category wins, and Tags from every matching Rule add up. Starter Rules came with the app and are yours to edit, reorder or delete.")
                .font(.system(size: 13))
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            stats
        List(selection: selection(rules)) {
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
        .scrollContentBackground(.hidden)
        .padding(8)
        .cardBackground()
        }
        .pageLayout()

        if let request = model.ruleEditor {
            RuleEditor(request: request) { ruleToDelete = $0 }
                .id(request.id)
                .frame(width: 380)
                .cardBackground()
                .padding([.top, .trailing, .bottom], Theme.pagePadding)
        }
        }
        .navigationTitle("Rules")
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

    private var stats: some View {
        let all = model.transactions
        let byRule = all.filter { if case .rule = $0.categorySource { true } else { false } }.count
        let byHand = all.filter { $0.categorySource == .setByHand }.count
        let uncategorized = all.filter { $0.category.id == LoonieCore.Category.uncategorizedID }.count
        return StatRow {
            StatCard(title: "Categorized by a Rule", value: "\(byRule) of \(all.count)") { EmptyView() }
            StatCard(title: "Categorized by you", value: "\(byHand)") { EmptyView() }
            StatCard(title: "Uncategorized", value: "\(uncategorized)",
                     valueColor: uncategorized > 0 ? Theme.warn : Theme.ink) { EmptyView() }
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

/// The merchants no Rule matches yet, with their transaction count and
/// Spend, each with Create Rule… filled in from it.
private struct UnmatchedMerchantsSection: View {
    @Environment(AppModel.self) private var model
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
                    Button("Create Rule…") { model.createRule(forMerchant: merchant.merchantName) }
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
