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
            .padding(10)
            .background(.bar)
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
                    .foregroundStyle(item.kind == .failed ? Color.red : Color.secondary)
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
        case .added: Image(systemName: "plus.circle.fill").foregroundStyle(.blue)
        case .skipped: Image(systemName: "equal.circle.fill").foregroundStyle(.secondary)
        case .failed: Image(systemName: "exclamationmark.octagon.fill").foregroundStyle(.red)
        }
    }
}
