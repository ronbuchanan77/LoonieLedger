import LoonieCore
import SwiftUI

/// Where the money goes (prototype variant B1): the Alert strip on top, a
/// missing-Statement warning, a treemap of Categories to drill into
/// (Category → merchant → transactions) with a breadcrumb back to All Spend,
/// a 12-month strip, and a side panel ranking what the treemap shows against
/// the period before. Every figure comes from the Core's Spend queries.
struct SpendScreen: View {
    @Environment(AppModel.self) private var model
    @State private var range: SpendRange = .last3Months
    /// Set when a month in the strip is chosen; it replaces the range.
    @State private var focusedMonth: StatementMonth?
    @State private var categoryID: String?
    @State private var merchant: String?
    @State private var data = SpendData()

    private var currentMonth: StatementMonth { .containing(.now) }

    private var period: SpendPeriod {
        focusedMonth.map(SpendPeriod.month) ?? SpendPeriod(range: range, endingWith: currentMonth)
    }

    private var query: Query {
        Query(period: period, categoryID: categoryID, merchant: merchant, revision: model.revision)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.sectionSpacing) {
                PageHeader(title: "Spend", eyebrow: period.label) {
                    SegmentedTabs(options: SpendRange.allCases.map { (Optional($0), $0.title) }, selection: rangeSelection)
                }
                if let error = data.error {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.bad)
                }
                if !data.missing.isEmpty {
                    MissingStatementsWarning(missing: data.missing) { model.selectedScreen = .statements }
                }
                summaryCards
                HStack(alignment: .top, spacing: Theme.sectionSpacing) {
                    Card(padding: 24, spacing: 16) {
                        breadcrumb
                        Treemap(
                            items: data.breakdown?.items.filter { $0.spendCents > 0 } ?? [],
                            selectedID: merchant,
                            isDrilledIn: categoryID != nil,
                            choose: choose
                        )
                        .frame(height: 380)
                    }
                    SidePanel(
                        breakdown: data.breakdown,
                        isDrilledIn: categoryID != nil,
                        merchant: merchant,
                        transactions: data.transactions,
                        choose: choose,
                        move: moveMerchant
                    )
                    .frame(width: 300, height: 464)
                }
                MonthStrip(
                    months: data.months,
                    period: period,
                    colorHex: data.category?.colorHex,
                    scopeName: data.category?.name ?? "All Spend",
                    choose: chooseMonth
                )
                AlertStrip()
            }
            .pageLayout()
        }
        .navigationTitle("Spend")
        .task(id: query) { load() }
    }

    // MARK: - Summary cards

    private var summaryCards: some View {
        let items = data.breakdown?.items ?? []
        let largest = items.max { $0.spendCents < $1.spendCents }
        let count = items.reduce(0) { $0 + $1.transactionCount }
        return StatRow {
            StatCard(title: data.category?.name ?? "All Spend", value: (data.breakdown?.totalCents ?? 0).formattedAsCAD) {
                Text("\(count.counted("transaction")) · \(period.label)")
            }
            StatCard(title: categoryID == nil ? "Largest category" : "Largest merchant",
                     value: largest.map(\.spendCents.formattedAsCAD) ?? "–") {
                HStack(spacing: 8) {
                    if let largest {
                        Badge(largest.share.percent)
                        Text(largest.name).lineLimit(1)
                    } else {
                        Text("No Spend in this period")
                    }
                }
            }
            StatCard(title: "Excluded", value: (data.excluded?.cents ?? 0).formattedAsCAD) {
                if let excluded = data.excluded, excluded.transactionCount > 0 {
                    Button("\(excluded.transactionCount.counted("transaction")) left out ›") { model.selectedScreen = .excluded }
                        .buttonStyle(.link)
                        .help("Left out of Spend. Open the Excluded screen.")
                } else {
                    Text("Nothing left out")
                }
            }
        }
    }

    // MARK: - Breadcrumb

    private var breadcrumb: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            crumb("All Spend", isLink: categoryID != nil) {
                categoryID = nil
                merchant = nil
            }
            if let category = data.category {
                chevron
                crumb(category.name, isLink: merchant != nil) { merchant = nil }
            }
            if let merchant {
                chevron
                crumb(merchant, isLink: false) {}
            }
        }
    }

    private var chevron: some View {
        Text("›").font(.system(size: 15, weight: .semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
    }

    private func crumb(_ title: String, isLink: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(isLink ? Theme.accent : Theme.ink)
                .lineLimit(1)
        }
        .buttonStyle(.plain)
        .disabled(!isLink)
    }

    // MARK: - Choosing

    private var rangeSelection: Binding<SpendRange?> {
        Binding(
            get: { focusedMonth == nil ? range : nil },
            set: { newValue in
                if let newValue { range = newValue }
                focusedMonth = nil
                merchant = nil
            }
        )
    }

    /// A treemap block or side-panel row: a Category drills in; a merchant is
    /// chosen (or let go when chosen again).
    private func choose(_ item: SpendItem) {
        if categoryID == nil {
            categoryID = item.id
            merchant = nil
        } else {
            merchant = merchant == item.id ? nil : item.id
        }
    }

    /// Moves every transaction of a merchant on screen (this period and
    /// Category) to another Category, Excluded ones included.
    private func moveMerchant(_ item: SpendItem, to newCategoryID: String) {
        guard let tracker = model.tracker, let categoryID, newCategoryID != categoryID,
              let ids = try? tracker.spendTransactions(in: period, categoryID: categoryID, merchant: item.id,
                                                       includingExcluded: true).map(\.id) else { return }
        if merchant == item.id { merchant = nil }
        model.setCategoryByHand(newCategoryID, for: ids)
    }

    private func chooseMonth(_ month: StatementMonth) {
        focusedMonth = focusedMonth == month ? nil : month
        merchant = nil
    }

    private func load() {
        guard let tracker = model.tracker else { return }
        do {
            var loaded = SpendData()
            if let categoryID {
                loaded.category = try tracker.categories().first { $0.id == categoryID }
                loaded.breakdown = try tracker.spendByMerchant(in: period, categoryID: categoryID)
                if let merchant {
                    loaded.transactions = try tracker.spendTransactions(
                        in: period, categoryID: categoryID, merchant: merchant, includingExcluded: true
                    )
                }
            } else {
                loaded.breakdown = try tracker.spendByCategory(in: period)
            }
            loaded.months = try tracker.spendByMonth(months: 12, endingWith: currentMonth, categoryID: categoryID)
            loaded.missing = try tracker.missingStatements(in: period)
            loaded.excluded = try tracker.excludedTotal(in: period, categoryID: categoryID, merchant: merchant)
            data = loaded
        } catch {
            data.error = "Couldn't work out Spend: \(error.localizedDescription)"
        }
    }

    private struct Query: Equatable {
        var period: SpendPeriod
        var categoryID: String?
        var merchant: String?
        var revision: Int
    }
}

/// What the Spend screen shows, as the Core returned it.
private struct SpendData {
    var category: LoonieCore.Category?
    var breakdown: SpendBreakdown?
    var months: [MonthSpend] = []
    var missing: [MissingStatement] = []
    /// Merchant transactions, the Excluded ones included (shown crossed out).
    var transactions: [TransactionListItem] = []
    /// What Excluding took out of what is on screen.
    var excluded: ExcludedTotal?
    var error: String?
}

// MARK: - Alert strip

/// Where Alerts will appear (Milestone 3). Until then nothing needs a look.
private struct AlertStrip: View {
    var body: some View {
        Card(spacing: 4) {
            Text("Nothing needs a look").font(.system(size: 13, weight: .semibold))
            Text("You are all caught up.").font(.system(size: 13)).foregroundStyle(Theme.muted)
        }
    }
}

// MARK: - Missing Statements

private struct MissingStatementsWarning: View {
    let missing: [MissingStatement]
    let goToStatements: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Theme.warn)
            Text("Missing a Statement: \(summary). Totals for \(missing.count == 1 ? "that month" : "those months") are incomplete.")
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button("Go to Statements", action: goToStatements).buttonStyle(.link)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.warnSoft))
    }

    /// e.g. "Basic Bank Account ••2345 (Feb 2026), Scotia Momentum Visa ••4417 (Jan 2026, Feb 2026)".
    private var summary: String {
        var order: [Account] = []
        var months: [String: [StatementMonth]] = [:]
        for gap in missing {
            if months[gap.account.id] == nil { order.append(gap.account) }
            months[gap.account.id, default: []].append(gap.month)
        }
        return order.map { account in
            "\(account.name) ••\(account.lastFour) (\((months[account.id] ?? []).map(\.shortName).joined(separator: ", ")))"
        }.joined(separator: ", ")
    }
}

// MARK: - Treemap

/// Blocks sized by Spend, largest first, each with its share and count.
private struct Treemap: View {
    let items: [SpendItem]
    let selectedID: String?
    let isDrilledIn: Bool
    let choose: (SpendItem) -> Void

    var body: some View {
        GeometryReader { geometry in
            let bounds = CGRect(origin: .zero, size: geometry.size)
            ZStack(alignment: .topLeading) {
                if items.isEmpty {
                    ContentUnavailableView("No Spend in this period", systemImage: "chart.pie",
                                           description: Text("Import a Statement, or choose another date range."))
                        .frame(width: bounds.width, height: bounds.height)
                }
                ForEach(Self.layout(items, in: bounds), id: \.item.id) { tile in
                    tileView(tile.item, area: tile.rect.width * tile.rect.height / max(bounds.width * bounds.height, 1))
                        .frame(width: max(tile.rect.width - 3, 0), height: max(tile.rect.height - 3, 0))
                        .offset(x: tile.rect.minX + 1.5, y: tile.rect.minY + 1.5)
                }
            }
        }
        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.track))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private func tileView(_ item: SpendItem, area: CGFloat) -> some View {
        Button { choose(item) } label: {
            VStack(alignment: .leading, spacing: 2) {
                if area > 0.03 {
                    Text(item.name).font(.headline).lineLimit(2)
                    Text(item.spendCents.formattedAsCAD).font(.title2.weight(.semibold)).monospacedDigit()
                    Text("\(item.share.percent) · \(item.transactionCount.counted("transaction"))")
                        .font(.caption).opacity(0.9)
                } else if area > 0.008 {
                    Text(item.name).font(.caption.weight(.semibold)).lineLimit(2)
                }
            }
            .foregroundStyle(.white)
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color(hex: item.colorHex)))
            .opacity(opacity(of: item))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("\(item.name): \(item.spendCents.formattedAsCAD), \(item.share.percent), \(item.transactionCount.counted("transaction"))")
        .accessibilityLabel("\(item.name), \(item.spendCents.formattedAsCAD), \(item.share.percent)")
    }

    private func opacity(of item: SpendItem) -> Double {
        if let selectedID { return selectedID == item.id ? 1 : 0.45 }
        guard isDrilledIn, let largest = items.first?.spendCents, largest > 0 else { return 1 }
        return 0.6 + 0.4 * Double(item.spendCents) / Double(largest)
    }

    /// Splits `rect` in two along its longer side, about half the Spend on
    /// each side, and recurses. `items` must be largest first.
    static func layout(_ items: [SpendItem], in rect: CGRect) -> [(item: SpendItem, rect: CGRect)] {
        guard let first = items.first else { return [] }
        if items.count == 1 { return [(first, rect)] }
        let total = items.reduce(0) { $0 + $1.spendCents }
        var accumulated = 0
        var split = 0
        while split < items.count - 1, accumulated + items[split].spendCents <= total / 2 {
            accumulated += items[split].spendCents
            split += 1
        }
        if split == 0 {
            accumulated = first.spendCents
            split = 1
        }
        let fraction = total > 0 ? CGFloat(accumulated) / CGFloat(total) : 0.5
        let (a, b) = rect.width >= rect.height
            ? rect.divided(atDistance: rect.width * fraction, from: .minXEdge)
            : rect.divided(atDistance: rect.height * fraction, from: .minYEdge)
        return layout(Array(items[..<split]), in: a) + layout(Array(items[split...]), in: b)
    }
}

// MARK: - Month strip

/// Spend for each of the last 12 months; the months in the period stand out.
private struct MonthStrip: View {
    let months: [MonthSpend]
    let period: SpendPeriod
    let colorHex: String?
    let scopeName: String
    let choose: (StatementMonth) -> Void

    var body: some View {
        Card(padding: 24) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Month by month: choose one to look at just that month")
                    Spacer()
                    Text(scopeName == "All Spend" ? scopeName : "\(scopeName) only")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                HStack(alignment: .bottom, spacing: 6) {
                    ForEach(months, id: \.month) { month in
                        bar(month)
                    }
                }
                .frame(height: 96)
            }
        }
    }

    private func bar(_ month: MonthSpend) -> some View {
        let largest = max(months.map(\.spendCents).max() ?? 0, 1)
        let isInPeriod = period.months.contains(month.month)
        let fraction = max(CGFloat(month.spendCents) / CGFloat(largest), 0.03)
        return Button { choose(month.month) } label: {
            VStack(spacing: 4) {
                GeometryReader { geometry in
                    VStack {
                        Spacer(minLength: 0)
                        RoundedRectangle(cornerRadius: 3)
                            .fill(isInPeriod ? (colorHex.map(Color.init(hex:)) ?? Theme.accent) : Theme.border)
                            .frame(height: geometry.size.height * fraction)
                    }
                }
                Text(month.month.shortMonthName)
                    .font(.caption2.weight(isInPeriod ? .bold : .regular))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .help("\(month.month.longName): \(month.spendCents.formattedAsCAD)")
        .accessibilityLabel("\(month.month.longName): \(month.spendCents.formattedAsCAD)")
    }
}

// MARK: - Side panel

/// Categories or merchants ranked, each against the period before; with a
/// merchant chosen, its transactions.
private struct SidePanel: View {
    let breakdown: SpendBreakdown?
    let isDrilledIn: Bool
    let merchant: String?
    let transactions: [TransactionListItem]
    let choose: (SpendItem) -> Void
    /// Moves a merchant's transactions to another Category (drilled in only).
    let move: (SpendItem, String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).lineLimit(1)
                Text(subtitle).foregroundStyle(.secondary)
            }
            .padding(14)
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if merchant != nil {
                        Text("Not your own spending, like a work expense? Choose Exclude.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                        ForEach(transactions) { TransactionRow(transaction: $0) }
                    } else {
                        ForEach(breakdown?.items ?? []) { item in
                            RankedRow(item: item, move: isDrilledIn ? { move(item, $0) } : nil) { choose(item) }
                        }
                    }
                }
                .padding(6)
            }
        }
        .cardBackground()
    }

    private var title: String {
        merchant ?? (isDrilledIn ? "Merchants" : "Categories")
    }

    private var subtitle: String {
        if merchant != nil {
            let counted = transactions.filter { $0.exclusion == nil }
            let total = counted.reduce(0) { $0 + $1.amountCents }
            let excluded = transactions.count - counted.count
            return "\(counted.count.counted("transaction")) · \(total.formattedAsCAD)"
                + (excluded > 0 ? " · \(excluded) Excluded" : "")
        }
        return "Compared with the period before"
    }
}

private struct RankedRow: View {
    let item: SpendItem
    /// For a merchant row: moves its transactions to the chosen Category.
    var move: ((String) -> Void)?
    let action: () -> Void
    @State private var isNaming = false

    var body: some View {
        HStack(spacing: 0) {
            mainButton
            if let move { MoveToCategoryMenu(move: move) { isNaming = true } }
        }
        .contextMenu {
            if let move { MoveToCategoryMenuItems(move: move) { isNaming = true } }
        }
        .newCategoryPrompt(isPresented: $isNaming) { move?($0.id) }
    }

    private var mainButton: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Circle().fill(Color(hex: item.colorHex)).frame(width: 10, height: 10)
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.name).fontWeight(.semibold).lineLimit(1)
                    Text("\(item.transactionCount.counted("transaction")) · \(item.share.percent)")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 1) {
                    Text(item.spendCents.formattedAsCAD).fontWeight(.semibold).monospacedDigit()
                    Text(change).font(.caption).foregroundStyle(isBigRise ? Theme.warn : Theme.muted)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var change: String {
        guard let change = item.changeFromPrevious else { return "new" }
        let percent = Int((change * 100).rounded())
        return "\(percent >= 0 ? "+" : "")\(percent)% vs before"
    }

    private var isBigRise: Bool { (item.changeFromPrevious ?? 0) > 0.15 }
}

private struct TransactionRow: View {
    @Environment(AppModel.self) private var model
    let transaction: TransactionListItem

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(transaction.date.formatted).fontWeight(.semibold)
                Text("\(transaction.accountName) ••\(transaction.accountLastFour)")
                    .font(.caption).foregroundStyle(.secondary)
                Text(transaction.rawDescription)
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                if let exclusion = transaction.exclusion {
                    ExclusionLabel(exclusion: exclusion).padding(.top, 2)
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                CategoryPicker(transaction: transaction)
                    .controlSize(.small)
                    .frame(maxWidth: 130)
                Text(transaction.amountCents.formattedAsCAD)
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    .crossedOut(transaction.exclusion != nil)
                if let exclusion = transaction.exclusion {
                    PutBackButton(transactionID: transaction.id, exclusion: exclusion).buttonStyle(.link)
                } else {
                    ExcludeButton(ids: [transaction.id]).buttonStyle(.link)
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 8)
    }
}

// MARK: - Formatting

private extension Int {
    /// e.g. 1 → "1 transaction", 3 → "3 transactions".
    func counted(_ noun: String) -> String { "\(self) \(noun)\(self == 1 ? "" : "s")" }
}

private extension Double {
    /// A share as a whole percentage, e.g. 0.475 → "48%".
    var percent: String { "\(Int((self * 100).rounded()))%" }
}

private extension StatementMonth {
    var firstDay: Date? {
        Calendar(identifier: .gregorian).date(from: DateComponents(year: year, month: month, day: 1))
    }

    /// e.g. "Feb".
    var shortMonthName: String { firstDay?.formatted(.dateTime.month(.abbreviated)) ?? iso }

    /// e.g. "Feb 2026".
    var shortName: String { firstDay?.formatted(.dateTime.month(.abbreviated).year()) ?? iso }

    /// e.g. "February 2026".
    var longName: String { firstDay?.formatted(.dateTime.month(.wide).year()) ?? iso }
}

private extension SpendPeriod {
    /// e.g. "February 2026", "Oct – Dec 2026" or "Nov 2025 – Jan 2026".
    var label: String {
        if first == last { return last.longName }
        let start = first.year == last.year ? first.shortMonthName : first.shortName
        return "\(start) – \(last.shortName)"
    }
}
