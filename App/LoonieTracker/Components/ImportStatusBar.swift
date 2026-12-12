import LoonieCore
import SwiftUI

/// Shows each file of the current or last import: its progress, then its
/// result (added, skipped as a duplicate, or could not be read).
struct ImportStatusBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if !model.importQueue.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(model.isImporting ? "Reading Statements…" : "Import finished").font(.headline)
                    Spacer()
                    if !model.isImporting {
                        Button("Dismiss") { model.dismissImportResults() }
                    }
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(model.importQueue) { ImportItemRow(item: $0) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 160)
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .cardBackground()
            .padding([.horizontal, .bottom], Theme.pagePadding)
        }
    }
}

private struct ImportItemRow: View {
    let item: ImportItem

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            icon.frame(width: 16)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.fileName).fontWeight(.semibold)
                Text(item.message)
                    .foregroundStyle(item.kind == .failed ? Theme.bad : Color.secondary)
                if case .finished(.success(.added(let statement))) = item.state {
                    ImportReviewLinks(statement: statement)
                }
            }
        }
    }

    @ViewBuilder private var icon: some View {
        switch item.kind {
        case .inProgress:
            if case .reading = item.state {
                ProgressView().controlSize(.small)
            } else {
                Image(systemName: "clock").foregroundStyle(.secondary)
            }
        case .added: Image(systemName: "plus.circle.fill").foregroundStyle(Theme.accent)
        case .skipped: Image(systemName: "equal.circle.fill").foregroundStyle(.secondary)
        case .failed: Image(systemName: "exclamationmark.octagon.fill").foregroundStyle(Theme.bad)
        }
    }
}

/// Under an added Statement: how many of its transactions are Uncategorized,
/// linking to them (Transactions, filtered to that Statement's
/// Uncategorized), and Review… to reopen its review (which opens by itself
/// when the import finishes) and Exclude any before they reach Spend.
private struct ImportReviewLinks: View {
    @Environment(AppModel.self) private var model
    let statement: ImportedStatement

    var body: some View {
        let uncategorized = model.importReview(forStatement: statement.statementID)?.uncategorizedCount ?? 0
        HStack(spacing: 12) {
            if uncategorized > 0 {
                Button("\(uncategorized) Uncategorized") { model.showUncategorized(addedByStatement: statement.statementID) }
                    .help("Show this Statement's Uncategorized transactions")
            } else if statement.transactionsAdded > 0 {
                Text("None Uncategorized").foregroundStyle(.secondary)
            }
            if statement.transactionsAdded > 0 {
                Button("Review…") { model.importReviewRequest = ImportReviewRequest(statements: [statement]) }
                    .help("Tick work expenses and other transactions that aren't your own spending, and Exclude them")
            }
        }
        .buttonStyle(.link)
        .font(.callout)
    }
}
