import LoonieCore
import SwiftUI

/// Every transaction, newest first, with search and filters. Each row's
/// Category can be changed in place; selecting rows offers Set Category for
/// them all, and selecting one opens its details panel.
struct TransactionsScreen: View {
    @Environment(AppModel.self) private var model
    @State private var filter = TransactionFilter()
    @State private var selection: Set<String> = []
    @State private var isShowingDetails = true

    var body: some View {
        let listed = model.transactions(matching: filter)
        VStack(spacing: 0) {
            if model.transactions.isEmpty {
                ContentUnavailableView(
                    "No transactions yet",
                    systemImage: "tray.and.arrow.down",
                    description: Text("Drop a Scotiabank PDF Statement onto this window to import it.")
                )
            } else {
                TagsSummary(selectedTag: $filter.tag)
                filterBar
                if let offer = model.teachingOffer { TeachingOfferBar(offer: offer) }
                if selection.count > 1 { bulkBar }
                Divider()
                if listed.isEmpty {
                    ContentUnavailableView.search(text: filter.search)
                } else {
                    table(listed)
                }
                summary(listed)
            }
        }
        .navigationTitle("Transactions")
        .onAppear(perform: takePendingFilter)
        .onChange(of: model.pendingTransactionFilter) { takePendingFilter() }
        .onChange(of: filter) {
            // Never act on rows the filters now hide.
            selection.formIntersection(model.transactions(matching: filter).map(\.id))
        }
        .searchable(text: $filter.search, prompt: "Merchant, description, Category, #tag or amount")
        .inspector(isPresented: $isShowingDetails) {
            Group {
                if selection.count == 1, let id = selection.first,
                   let transaction = model.transactions.first(where: { $0.id == id }) {
                    TransactionDetailsPanel(transaction: transaction)
                        .id(transaction.id)
                } else {
                    ContentUnavailableView(
                        selection.isEmpty ? "No transaction selected" : "\(selection.count) selected",
                        systemImage: "sidebar.right",
                        description: Text(selection.isEmpty
                            ? "Select a transaction to see why it has its Category."
                            : "Use Set Category, Add a Tag or Exclude above to change them all.")
                    )
                }
            }
            .inspectorColumnWidth(min: 280, ideal: 320, max: 420)
        }
        .toolbar {
            ToolbarItem {
                Button { isShowingDetails.toggle() } label: {
                    Label("Details", systemImage: "sidebar.right")
                }
                .help("Show or hide the details panel")
            }
        }
    }

    // MARK: Filters

    private var filterBar: some View {
        HStack(spacing: 12) {
            Picker("Show", selection: $filter.show) {
                Text("All").tag(TransactionFilter.Show.all)
                Text("Uncategorized · \(uncategorizedCount)").tag(TransactionFilter.Show.uncategorized)
                Text("Unmatched Refunds · \(model.unmatchedRefunds().count)").tag(TransactionFilter.Show.unmatchedRefunds)
                Text("Excluded · \(excludedCount)").tag(TransactionFilter.Show.excluded)
                Text("Transfers").tag(TransactionFilter.Show.transfers)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()

            Picker("Account", selection: $filter.accountID) {
                Text("All Accounts").tag(String?.none)
                ForEach(model.accounts) { account in
                    Text("\(account.name) ••\(account.lastFour)").tag(Optional(account.id))
                }
            }
            .fixedSize()

            Picker("Category", selection: $filter.categoryID) {
                Text("All Categories").tag(String?.none)
                ForEach(model.categories) { category in
                    Text(category.name).tag(Optional(category.id))
                }
            }
            .fixedSize()

            if let statementID = filter.statementID {
                Button {
                    filter.statementID = nil
                } label: {
                    Label("From \(statementName(statementID))", systemImage: "xmark.circle.fill")
                }
                .help("Show transactions from every Statement")
            }

            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    /// Takes up a filter set elsewhere (the import result's Uncategorized link).
    private func takePendingFilter() {
        guard let pending = model.pendingTransactionFilter else { return }
        filter = pending
        model.pendingTransactionFilter = nil
    }

    private func statementName(_ id: String) -> String {
        model.statements.first { $0.id == id }?.fileName ?? "one Statement"
    }

    private var uncategorizedCount: Int {
        model.transactions.filter { $0.category.id == LoonieCore.Category.uncategorizedID }.count
    }

    private var excludedCount: Int {
        model.transactions.filter { $0.exclusion != nil }.count
    }

    // MARK: Bulk

    private var bulkBar: some View {
        HStack(spacing: 12) {
            Text("\(selection.count) selected").bold()
            Menu("Set Category") {
                ForEach(model.categories) { category in
                    Button(category.name) { model.setCategory(category.id, for: Array(selection)) }
                }
            }
            .fixedSize()
            AddTagMenu(ids: Array(selection))
            ExcludeButton(ids: Array(selection))
            if model.transactions.contains(where: { selection.contains($0.id) && $0.exclusion != nil }) {
                Button("Put back") { model.putBack(Array(selection)) }
            }
            Button("Clear selection") { selection = [] }
                .buttonStyle(.link)
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.quaternary.opacity(0.5))
    }

    // MARK: List

    private func table(_ listed: [TransactionListItem]) -> some View {
        Table(listed, selection: $selection) {
            TableColumn("Date") { Text($0.date.formatted).monospacedDigit() }
                .width(min: 90, ideal: 100, max: 120)
            TableColumn("Merchant") { item in
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        Text(item.merchantName).crossedOut(item.exclusion != nil)
                        if item.note != nil {
                            Image(systemName: "note.text").foregroundStyle(.secondary).help(item.note ?? "")
                        }
                    }
                    Text(item.rawDescription)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            TableColumn("Category") { item in
                RowCategoryPicker(transaction: item)
            }
            .width(min: 140, ideal: 170)
            TableColumn("Tags") { item in
                Text(item.tags.map { "#\($0)" }.joined(separator: " "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            .width(min: 60, ideal: 110)
            TableColumn("Account") { Text("\($0.accountName) ••\($0.accountLastFour)") }
                .width(min: 120, ideal: 180)
            TableColumn("Amount") { item in
                VStack(alignment: .trailing, spacing: 1) {
                    Text(item.amountCents.formattedAsCAD).crossedOut(item.exclusion != nil)
                    if let exclusion = item.exclusion {
                        Text("Excluded")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .help("\(exclusion.summary). \(exclusion.by.summary).")
                    }
                    if let original = item.originalAmount {
                        Text(original.formatted)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .monospacedDigit()
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 80, ideal: 100, max: 140)
        }
        .contextMenu(forSelectionType: String.self) { ids in
            if ids.count == 1, let id = ids.first {
                Button("Create a Rule from this…") { model.createRule(fromTransaction: id) }
            }
        }
    }

    private func summary(_ listed: [TransactionListItem]) -> some View {
        HStack {
            Text("\(listed.count) transaction\(listed.count == 1 ? "" : "s")")
            Spacer()
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
    }
}

/// "You moved X to Y. Do the same for every X?" after a hand Category change.
private struct TeachingOfferBar: View {
    @Environment(AppModel.self) private var model
    let offer: TeachingOffer

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "wand.and.stars").foregroundStyle(.tint)
            Text("You moved **\(offer.merchantName)** to **\(offer.categoryName)**. Do the same for every \(offer.merchantName), now and in future Statements?")
                .lineLimit(2)
            Spacer()
            Button("Create a Rule…") { model.acceptTeachingOffer() }
                .buttonStyle(.borderedProminent)
            Button("Just this one") { model.dismissTeachingOffer() }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color.accentColor.opacity(0.12))
    }
}

/// A row's Category, changeable in place, with where it came from beneath.
private struct RowCategoryPicker: View {
    @Environment(AppModel.self) private var model
    let transaction: TransactionListItem

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            CategoryPicker(transaction: transaction)
            Text(sourceLabel)
                .font(.caption2)
                .foregroundStyle(transaction.categorySource == .noRule ? Color.orange : Color.secondary)
        }
        .help(transaction.categorySource.summary)
    }

    private var sourceLabel: String {
        switch transaction.categorySource {
        case .rule: "By Rule"
        case .setByHand: "Set by you"
        case .noRule: "No Rule"
        }
    }
}

/// Picks a transaction's Category; choosing one sets it by hand and offers
/// "Do the same for every <merchant>?".
struct CategoryPicker: View {
    @Environment(AppModel.self) private var model
    let transaction: TransactionListItem

    var body: some View {
        Picker("Category", selection: Binding(
            get: { transaction.category.id },
            set: { newID in
                if newID != transaction.category.id { model.setCategoryByHand(newID, forTransaction: transaction.id) }
            }
        )) {
            ForEach(model.categories) { category in
                Label {
                    Text(category.name)
                } icon: {
                    Image(systemName: category.iconName).foregroundStyle(Color(hex: category.colorHex))
                }
                .tag(category.id)
            }
        }
        .labelsHidden()
    }
}
