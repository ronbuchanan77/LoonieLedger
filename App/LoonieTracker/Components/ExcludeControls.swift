import LoonieCore
import SwiftUI

/// "Exclude…": opens a small form asking why (an Exclusion Reason) and for an
/// optional note, then Excludes every transaction in `ids` with them.
struct ExcludeButton: View {
    @Environment(AppModel.self) private var model
    let ids: [String]
    var title = "Exclude…"

    @State private var isAsking = false

    var body: some View {
        Button(title) { isAsking = true }
            .disabled(ids.isEmpty)
            .help("Take out of Spend, with a reason")
            .popover(isPresented: $isAsking, arrowEdge: .bottom) {
                ExcludeForm(count: ids.count) { reason, note in
                    model.exclude(ids, reason: reason, note: note)
                    isAsking = false
                } cancel: {
                    isAsking = false
                }
            }
    }
}

/// Why Exclude it, and an optional note.
struct ExcludeForm: View {
    let count: Int
    let exclude: (ExclusionReason, String) -> Void
    let cancel: () -> Void

    @State private var reason: ExclusionReason = .workExpense
    @State private var note = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(count == 1 ? "Why exclude it?" : "Why exclude these \(count)?").font(.headline)
            Picker("Reason", selection: $reason) {
                ForEach(ExclusionReason.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.radioGroup)
            .labelsHidden()
            TextField("Note", text: $note, prompt: Text("Note (optional), e.g. Calgary trip"))
                .onSubmit { exclude(reason, note) }
            Text("It keeps its Category and Tags and is left out of Spend. Put it back at any time.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: cancel).keyboardShortcut(.cancelAction)
                Button(count == 1 ? "Exclude" : "Exclude \(count)") { exclude(reason, note) }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 300)
    }
}

/// "Excluded · Work expense · Calgary trip", with who Excluded it beneath.
struct ExclusionLabel: View {
    let exclusion: Exclusion

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(exclusion.summary)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Capsule().fill(Theme.track))
            Text(exclusion.by.summary)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }
}

extension Exclusion {
    /// e.g. "Excluded · Work expense · Calgary trip".
    var summary: String {
        (["Excluded", reason.title] + [note].compactMap { $0 }).joined(separator: " · ")
    }
}

extension ExcludedBy {
    /// "By you", `By Rule "…"` or "With its purchase".
    var summary: String {
        switch self {
        case .hand: "By you"
        case .rule(let rule): "By Rule \"\(rule.name)\""
        case .purchase: "With its purchase"
        }
    }
}

/// "Put back" for one Excluded transaction. A Refund Excluded with its
/// purchase can only be put back with the purchase, so it says so.
struct PutBackButton: View {
    @Environment(AppModel.self) private var model
    let transactionID: String
    let exclusion: Exclusion

    var body: some View {
        if case .purchase = exclusion.by {
            Button("Put back with its purchase") { model.putBack([transactionID]) }
                .help("Puts the purchase back into Spend too, so the Refund lowers it")
        } else {
            Button("Put back") { model.putBack([transactionID]) }
        }
    }
}

extension View {
    /// Crossed out and dimmed when `isExcluded`: how an Excluded amount shows.
    func crossedOut(_ isExcluded: Bool) -> some View {
        strikethrough(isExcluded).foregroundStyle(isExcluded ? .secondary : .primary)
    }
}
