import LoonieCore
import SwiftUI

/// Which Statements are loaded: a coverage grid (one row per Account, one cell
/// per Statement Month for the last 12 months) and the All Statements list
/// with Remove.
struct StatementsScreen: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.sectionSpacing) {
                VStack(alignment: .leading, spacing: 4) {
                    PageHeader(title: "Statements")
                    header
                }
                ImportCard()
                CoverageCard(coverage: model.coverage)
                AllStatementsCard(statements: model.statements)
            }
            .pageLayout()
        }
        .navigationTitle("Statements")
    }

    private var header: some View {
        let accountCount = model.coverage.accounts.count
        let missing = model.coverage.missingCount
        return HStack(spacing: 4) {
            Text("\(model.statements.count.counted("Statement")) across \(accountCount.counted("Account")).")
            if accountCount > 0 {
                if missing > 0 {
                    Text("\(missing.counted("month")) missing.").bold().foregroundStyle(Theme.warn)
                } else {
                    Text("No gaps.")
                }
            }
        }
        .font(.system(size: 13))
        .foregroundStyle(Theme.muted)
    }
}

private struct ImportCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "doc.badge.arrow.up").font(.system(size: 32)).foregroundStyle(.secondary)
            Text("Drop Scotiabank PDF Statements anywhere on this window").font(.headline)
            Text("Chequing, savings or credit card. As many at once as you like. The same Statement twice is skipped automatically.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Choose PDFs…") { model.isChoosingPDFs = true }
                .buttonStyle(.borderedProminent)
                .padding(.top, 4)
            Text("Or use File › Import Statements (⌘I).").font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(20)
        .background(RoundedRectangle(cornerRadius: Theme.cardRadius).fill(Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).strokeBorder(Theme.border, style: StrokeStyle(lineWidth: 1.5, dash: [6])))
    }
}

private struct CoverageCard: View {
    @Environment(AppModel.self) private var model
    let coverage: StatementCoverage

    var body: some View {
        Card {
            Text("What's loaded").font(.system(size: 15, weight: .semibold))
            Text("One square per Account per month. Card Statements count in the month they end (Nov 15 – Dec 14 is December). Dashed squares are missing: choose one to import it.")
                .font(.system(size: 13))
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            if coverage.accounts.isEmpty {
                Text("No Statements yet.").foregroundStyle(Theme.muted)
            } else {
                ScrollView(.horizontal) { grid }
            }
        }
    }

    private var grid: some View {
        Grid(horizontalSpacing: 6, verticalSpacing: 6) {
            GridRow {
                Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                ForEach(coverage.months, id: \.self) { month in
                    VStack(spacing: 0) {
                        Text(month.shortMonthName).font(.caption.weight(.semibold))
                        Text(String(month.year)).font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            ForEach(coverage.accounts) { row in
                GridRow {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(row.account.name).fontWeight(.semibold)
                        Text("\(row.account.kind.displayName) ••\(row.account.lastFour)")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(minWidth: 150, alignment: .leading)
                    ForEach(row.cells, id: \.month) { cell in
                        CoverageCellView(account: row.account, cell: cell) { model.isChoosingPDFs = true }
                    }
                }
            }
        }
    }
}

private struct CoverageCellView: View {
    let account: Account
    let cell: CoverageCell
    let importMissing: () -> Void

    var body: some View {
        if cell.isMissing {
            Button(action: importMissing) {
                Text("Missing")
                    .font(.caption2)
                    .foregroundStyle(Theme.warn)
                    .frame(width: 52, height: 44)
                    .background(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.warn, style: StrokeStyle(lineWidth: 1.2, dash: [4])))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("\(account.name), \(cell.month.longName): missing. Import it.")
            .accessibilityLabel("\(account.name), \(cell.month.longName): missing. Import it.")
        } else {
            VStack(spacing: 0) {
                Text("\(cell.transactionCount)").font(.callout.weight(.semibold)).monospacedDigit()
                Text("txns").font(.caption2).opacity(0.8)
            }
            .foregroundStyle(.white)
            .frame(width: 52, height: 44)
            .background(RoundedRectangle(cornerRadius: 6).fill(Theme.accent))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(account.name), \(cell.month.longName): loaded, \(cell.transactionCount.counted("transaction"))")
        }
    }
}

private struct AllStatementsCard: View {
    @Environment(AppModel.self) private var model
    let statements: [StatementListItem]
    @State private var toRemove: StatementListItem?

    var body: some View {
        Card {
            Text("All Statements").font(.system(size: 15, weight: .semibold))
            if statements.isEmpty {
                Text("Statements you import are listed here.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Table(statements) {
                    TableColumn("Account") { Text("\($0.account.name) ••\($0.account.lastFour)") }
                        .width(min: 140, ideal: 190)
                    TableColumn("Period") { Text("\($0.periodStart.formatted) – \($0.periodEnd.formatted)").monospacedDigit() }
                        .width(min: 170, ideal: 200)
                    TableColumn("File") { Text($0.fileName).foregroundStyle(.secondary) }
                    TableColumn("Transactions") { item in
                        Text("\(item.transactionCount)").monospacedDigit().frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    .width(min: 80, ideal: 90, max: 110)
                    TableColumn("Spend") { item in
                        Text(item.spendCents.formattedAsCAD).monospacedDigit().frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    .width(min: 80, ideal: 100, max: 140)
                    TableColumn("Imported") { Text($0.importedAt.formatted(date: .abbreviated, time: .omitted)).foregroundStyle(.secondary) }
                        .width(min: 90, ideal: 110)
                    TableColumn("") { item in
                        Button("Remove…") { toRemove = item }
                            .buttonStyle(.link)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    .width(70)
                }
                .frame(minHeight: CGFloat(min(statements.count, 12)) * 26 + 32)
            }
        }
        .confirmationDialog(
            "Remove \(toRemove?.fileName ?? "this Statement")?",
            isPresented: Binding(get: { toRemove != nil }, set: { if !$0 { toRemove = nil } }),
            presenting: toRemove
        ) { statement in
            Button("Remove \((statement.transactionCount - statement.sharedTransactionCount).counted("transaction"))", role: .destructive) {
                model.removeStatement(statement)
            }
        } message: { statement in
            Text("This removes the \(statement.account.name) Statement for \(statement.periodStart.formatted) – \(statement.periodEnd.formatted) and its \((statement.transactionCount - statement.sharedTransactionCount).counted("transaction")).\(statement.sharedTransactionCount > 0 ? " \(statement.sharedTransactionCount.counted("transaction")) another Statement also has will stay." : "") You can import it again later.")
        }
    }
}

private extension Int {
    /// e.g. 1 → "1 month", 3 → "3 months".
    func counted(_ noun: String) -> String { "\(self) \(noun)\(self == 1 ? "" : "s")" }
}

private extension AccountKind {
    var displayName: String {
        switch self {
        case .bank: "Bank Account"
        case .creditCard: "Credit Card"
        }
    }
}

private extension StatementMonth {
    private var firstDay: Date? {
        Calendar(identifier: .gregorian).date(from: DateComponents(year: year, month: month, day: 1))
    }

    /// e.g. "Feb".
    var shortMonthName: String { firstDay?.formatted(.dateTime.month(.abbreviated)) ?? iso }

    /// e.g. "February 2026".
    var longName: String { firstDay?.formatted(.dateTime.month(.wide).year()) ?? iso }
}
