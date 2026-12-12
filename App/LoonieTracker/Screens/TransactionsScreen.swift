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
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: Theme.sectionSpacing) {
                PageHeader(title: "Transactions") {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass").foregroundStyle(Theme.muted)
                        TextField("Search", text: $filter.search).textFieldStyle(.plain)
                    }
                    .font(.system(size: 13))
                    .padding(.horizontal, 10).frame(width: 220, height: 32)
                    .background(RoundedRectangle(cornerRadius: 9).fill(Theme.surface))
                    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Theme.border))
                    .help("Merchant, description, Category, #tag or amount")
                    Button { isShowingDetails.toggle() } label: {
                        Label("Details", systemImage: "sidebar.right")
                    }
                    .controlSize(.large)
                    .help("Show or hide the details panel")
                }
                if model.transactions.isEmpty {
                    ContentUnavailableView(
                        "No transactions yet",
                        systemImage: "tray.and.arrow.down",
                        description: Text("Drop a Scotiabank PDF Statement onto this window to import it.")
                    )
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
                    .cardBackground()
                } else {
                    TagsSummary(selectedTag: $filter.tag)
                    filterBar
                    if let offer = model.teachingOffer { TeachingOfferBar(offer: offer) }
                    if selection.count > 1 { bulkBar }
                    Group {
                        if listed.isEmpty {
                            ContentUnavailableView.search(text: filter.search)
                        } else {
                            table(listed)
                        }
                    }
                    .padding(8)
                    .cardBackground()
                    summary(listed)
                }
            }
            .padding(Theme.pagePadding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            if isShowingDetails {
                details
                    .frame(width: 300)
                    .frame(maxHeight: .infinity)
                    .cardBackground()
                    .padding([.top, .trailing, .bottom], Theme.pagePadding)
            }
        }
        .navigationTitle("Transactions")
        .onAppear(perform: takePendingFilter)
        .onChange(of: model.pendingTransactionFilter) { takePendingFilter() }
        .onChange(of: filter) {
            // Never act on rows the filters now hide.
            selection.formIntersection(model.transactions(matching: filter).map(\.id))
        }
    }

    @ViewBuilder
    private var details: some View {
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

    // MARK: Filters

    private var filterBar: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                pill("All", .all)
                pill("Uncategorized · \(uncategorizedCount)", .uncategorized)
                pill("Unmatched Refunds · \(model.unmatchedRefunds().count)", .unmatchedRefunds)
                pill("Excluded · \(excludedCount)", .excluded)
                pill("Transfers", .transfers)
            }
        HStack(spacing: 12) {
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
        }
    }

    private func pill(_ label: String, _ show: TransactionFilter.Show) -> some View {
        FilterPill(label: label, selected: filter.show == show) { filter.show = show }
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
        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.track))
    }

    // MARK: List

    private func table(_ listed: [TransactionListItem]) -> some View {
        Table(listed, selection: $selection) {
            TableColumn("Date") { Text($0.date.formatted).monospacedDigit() }
                .width(min: 84, ideal: 90, max: 120)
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
            .width(min: 90, ideal: 130)
            TableColumn("Category") { item in
                // Table cells don't reliably inherit the environment: while
                // scrolling, macOS can build one without the model and trap.
                RowCategoryPicker(transaction: item)
                    .environment(model)
            }
            .width(min: 130, ideal: 145)
            TableColumn("Tags") { item in
                Text(item.tags.map { "#\($0)" }.joined(separator: " "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            .width(min: 36, ideal: 50)
            TableColumn("Account") { Text("\($0.accountName) ••\($0.accountLastFour)") }
                .width(min: 70, ideal: 100)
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
            .width(min: 76, ideal: 80, max: 140)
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
        .padding(.horizontal, 4)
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
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.accentSoft))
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
                .foregroundStyle(transaction.categorySource == .noRule ? Theme.warn : Theme.muted)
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
