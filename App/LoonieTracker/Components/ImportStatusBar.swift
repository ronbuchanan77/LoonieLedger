import SwiftUI

/// Shows import progress, then one line per file from the last import.
struct ImportStatusBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.isImporting {
            HStack {
                ProgressView().controlSize(.small)
                Text("Importing…")
                Spacer()
            }
            .padding(10)
            .background(.bar)
        } else if !model.importResults.isEmpty {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(model.importResults) { line in
                        Label(line.message, systemImage: line.succeeded ? "checkmark.circle.fill" : "xmark.octagon.fill")
                            .foregroundStyle(line.succeeded ? Color.primary : Color.red)
                    }
                }
                Spacer()
                Button("Dismiss") { model.dismissImportResults() }
            }
            .padding(10)
            .background(.bar)
        }
    }
}
