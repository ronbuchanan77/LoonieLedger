import LoonieCore
import SwiftUI

/// A Tag as `#name` in a capsule, with an optional remove button.
struct TagChip: View {
    let name: String
    var onRemove: (() -> Void)?

    var body: some View {
        HStack(spacing: 3) {
            Text("#\(name)")
            if let onRemove {
                Button(action: onRemove) {
                    Image(systemName: "xmark").font(.caption2.bold())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Remove #\(name) from this transaction")
            }
        }
        .font(.caption)
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(Capsule().fill(.quaternary))
    }
}

/// The Tags summary above the Transactions list: one card per Tag with its
/// Spend and count. Choosing a card filters the list to that Tag (choosing it
/// again shows all), and offers Rename… and Remove from all transactions.
struct TagsSummary: View {
    @Environment(AppModel.self) private var model
    /// The Tag the Transactions list is filtered to.
    @Binding var selectedTag: String?

    @State private var renaming: String?
    @State private var newName = ""
    @State private var confirmingDelete: String?

    var body: some View {
        let summaries = model.tagSummaries()
        if !summaries.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Tags").font(.headline)
                    Text("Tags group Spend across Categories. Choose one to filter.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(summaries) { summary in card(summary) }
                    }
                }
                if let tag = selectedTag { selectedTagBar(tag) }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .confirmationDialog(
                "Remove #\(confirmingDelete ?? "") from all transactions?",
                isPresented: Binding(get: { confirmingDelete != nil }, set: { if !$0 { confirmingDelete = nil } })
            ) {
                Button("Remove from all transactions", role: .destructive) {
                    if let tag = confirmingDelete {
                        model.deleteTag(tag)
                        selectedTag = nil
                    }
                }
            } message: {
                Text("Rules that add it stop adding it too.")
            }
        }
    }

    private func card(_ summary: TagSummary) -> some View {
        let isSelected = selectedTag == summary.name
        return Button {
            selectedTag = isSelected ? nil : summary.name
            renaming = nil
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text("#\(summary.name)").bold()
                Text(summary.spendCents.formattedAsCAD).monospacedDigit()
                Text("\(summary.transactionCount) transaction\(summary.transactionCount == 1 ? "" : "s")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(minWidth: 110, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(isSelected ? AnyShapeStyle(Color.accentColor.opacity(0.18)) : AnyShapeStyle(.quaternary.opacity(0.6)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(isSelected ? Color.accentColor : .clear)
            )
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func selectedTagBar(_ tag: String) -> some View {
        HStack(spacing: 10) {
            if renaming == tag {
                TextField("New name", text: $newName, prompt: Text("Rename #\(tag) everywhere, including Rules"))
                    .frame(maxWidth: 280)
                    .onSubmit { rename(tag) }
                Button("Rename") { rename(tag) }
                    .keyboardShortcut(.defaultAction)
                Button("Cancel") { renaming = nil }
                    .buttonStyle(.link)
            } else {
                Text("Showing **#\(tag)**")
                Button("Rename…") {
                    newName = tag
                    renaming = tag
                }
                .buttonStyle(.link)
                Button("Remove from all transactions") { confirmingDelete = tag }
                    .buttonStyle(.link)
                    .foregroundStyle(.red)
                Button("Show all") { selectedTag = nil }
                    .buttonStyle(.link)
            }
            Spacer()
        }
        .font(.callout)
    }

    private func rename(_ tag: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        renaming = nil
        guard !trimmed.isEmpty, trimmed != tag else { return }
        // Keep showing the Tag under its new name.
        if let renamed = model.renameTag(tag, to: trimmed) { selectedTag = renamed }
    }
}

/// Add a Tag for a selection of transactions: an existing Tag from the menu,
/// or a new one typed in.
struct AddTagMenu: View {
    @Environment(AppModel.self) private var model
    let ids: [String]

    @State private var isTypingNew = false
    @State private var newTag = ""

    var body: some View {
        Menu("Add a Tag") {
            ForEach(model.tagSummaries()) { summary in
                Button("#\(summary.name)") { model.addTag(summary.name, to: ids) }
            }
            Divider()
            Button("New Tag…") {
                newTag = ""
                isTypingNew = true
            }
        }
        .fixedSize()
        .popover(isPresented: $isTypingNew) {
            HStack {
                TextField("Tag", text: $newTag, prompt: Text("e.g. vacation-2026"))
                    .frame(width: 200)
                    .onSubmit(addNew)
                Button("Add", action: addNew)
                    .keyboardShortcut(.defaultAction)
            }
            .padding()
        }
    }

    private func addNew() {
        isTypingNew = false
        guard !newTag.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        model.addTag(newTag, to: ids)
    }
}

/// A transaction's Tags in its details panel: each removable, a field to add
/// one, and suggestions from the Tags already in use.
struct TagEditor: View {
    @Environment(AppModel.self) private var model
    let transaction: TransactionListItem

    @State private var newTag = ""

    var body: some View {
        let suggestions = model.tagSummaries().map(\.name).filter { !transaction.tags.contains($0) }
        let typed = newTag.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "#")).lowercased()
        let shown = (typed.isEmpty ? suggestions : suggestions.filter { $0.contains(typed) }).prefix(6)

        if transaction.tags.isEmpty {
            Text("No Tags").foregroundStyle(.secondary)
        } else {
            FlowRow(transaction.tags) { tag in
                TagChip(name: tag) { model.removeTag(tag, from: transaction.id) }
            }
        }
        HStack {
            TextField("Add a Tag", text: $newTag, prompt: Text("Add a Tag, e.g. vacation-2026"))
                .labelsHidden()
                .onSubmit { add(newTag) }
            Button("Add") { add(newTag) }
                .disabled(typed.isEmpty)
        }
        if !shown.isEmpty {
            FlowRow(Array(shown)) { tag in
                Button("+ #\(tag)") { add(tag) }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
    }

    private func add(_ tag: String) {
        guard !tag.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        model.addTag(tag, to: [transaction.id])
        newTag = ""
    }
}

/// Lays its items out left to right, wrapping onto new lines.
struct FlowRow<Item: Hashable, Content: View>: View {
    let items: [Item]
    let content: (Item) -> Content

    init(_ items: [Item], @ViewBuilder content: @escaping (Item) -> Content) {
        self.items = items
        self.content = content
    }

    var body: some View {
        FlowLayout(spacing: 6) {
            ForEach(items, id: \.self) { content($0) }
        }
    }
}

private struct FlowLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(subviews, width: bounds.width) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            if needed > width, !current.indices.isEmpty {
                rows.append(current)
                current = Row()
            }
            current.width = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            current.height = max(current.height, size.height)
            current.indices.append(index)
        }
        if !current.indices.isEmpty { rows.append(current) }
        return rows
    }
}
