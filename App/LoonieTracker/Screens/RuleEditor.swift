import LoonieCore
import SwiftUI

/// The Rule editor: conditions (All or Any), actions, Stop, "Also apply to
/// transactions already imported", and a live preview that runs the Core's
/// dry run (the same code that saving runs) on every change.
///
/// It opens on any `RuleDraft` (see `AppModel.openNewRuleEditor(_:)`), so a
/// Rule can be pre-filled from a transaction or merchant.
struct RuleEditor: View {
    @Environment(AppModel.self) private var model
    let request: RuleEditorRequest
    let onDelete: (Rule) -> Void

    @State private var name: String
    @State private var match: RuleMatch
    @State private var conditions: [ConditionDraft]
    @State private var categoryID: String
    @State private var tagsText: String
    @State private var renameTo: String
    @State private var exclude: ExclusionReason?
    @State private var stops: Bool
    @State private var isEnabled: Bool
    @State private var appliesToExisting: Bool
    @State private var isNamingCategory = false
    @State private var preview: RulePreview?

    init(request: RuleEditorRequest, onDelete: @escaping (Rule) -> Void) {
        self.request = request
        self.onDelete = onDelete
        let draft = request.draft
        _name = State(initialValue: draft.name)
        _match = State(initialValue: draft.match)
        _conditions = State(initialValue: draft.conditions.isEmpty
            ? [ConditionDraft(.merchantName(.contains([""])))]
            : draft.conditions.map(ConditionDraft.init))
        _categoryID = State(initialValue: draft.actions.categoryID ?? "")
        _tagsText = State(initialValue: draft.actions.addTags.map { "#\($0)" }.joined(separator: ", "))
        _renameTo = State(initialValue: draft.actions.renameMerchantTo ?? "")
        _exclude = State(initialValue: draft.actions.exclude)
        _stops = State(initialValue: draft.stopsProcessing)
        _isEnabled = State(initialValue: draft.isEnabled)
        _appliesToExisting = State(initialValue: draft.appliesTo == .allStatements)
    }

    private var isNew: Bool { request.ruleID == nil }

    /// What saving would save, built from the fields.
    private var draft: RuleDraft {
        let built = conditions.compactMap(\.condition)
        let tags = tagsText.split(separator: ",").map(String.init)
        let rename = renameTo.trimmingCharacters(in: .whitespaces)
        let trimmedName = name.trimmingCharacters(in: .whitespaces)
        return RuleDraft(
            name: trimmedName.isEmpty ? Self.suggestedName(built) : trimmedName,
            match: match,
            conditions: built,
            actions: RuleActions(
                categoryID: categoryID.isEmpty ? nil : categoryID,
                addTags: tags,
                renameMerchantTo: rename.isEmpty ? nil : rename,
                exclude: exclude
            ),
            stopsProcessing: stops,
            isEnabled: isEnabled,
            appliesTo: appliesToExisting ? .allStatements : .futureStatementsOnly
        )
    }

    /// Why the draft can't be saved yet, if it can't.
    private var problem: String? {
        let draft = draft
        if draft.conditions.isEmpty { return "Add at least one condition." }
        if conditions.contains(where: { $0.condition == nil }) { return "Finish or remove the empty condition." }
        let actions = draft.actions
        if actions.categoryID == nil && actions.addTags.isEmpty && actions.renameMerchantTo == nil
            && actions.exclude == nil && !draft.stopsProcessing {
            return "Choose at least one thing for the Rule to do."
        }
        return nil
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    TextField("Name", text: $name, prompt: Text(Self.suggestedName(draft.conditions)))
                    if request.isStarter {
                        Text("A Starter Rule. Change or delete it like any Rule you made.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Toggle("On", isOn: $isEnabled)
                } header: {
                    Text(isNew ? "New Rule" : "Edit Rule").font(.headline)
                }
                conditionsSection
                actionsSection
                Section {
                    Toggle("Also apply to transactions already imported", isOn: $appliesToExisting)
                    if !appliesToExisting {
                        Text("Only Statements you import after saving are affected.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Section("Preview") {
                    RulePreviewView(preview: preview, draft: draft, hasConditions: !draft.conditions.isEmpty)
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            Divider()
            footer
        }
        .task(id: PreviewKey(draft: draft, ruleID: request.ruleID, revision: model.revision)) {
            // A short pause so typing doesn't run a preview per keystroke.
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            let result = await model.previewRule(draft, replacing: request.ruleID)
            if !Task.isCancelled { preview = result }
        }
    }

    // MARK: Conditions

    private var conditionsSection: some View {
        Section {
            Picker("When a transaction matches", selection: $match) {
                Text("All of these").tag(RuleMatch.all)
                Text("Any of these").tag(RuleMatch.any)
            }
            ForEach($conditions) { $condition in
                ConditionRow(condition: $condition, accounts: model.accounts) {
                    conditions.removeAll { $0.id == condition.id }
                }
            }
            Button("Add a condition", systemImage: "plus") {
                conditions.append(ConditionDraft(.merchantName(.contains([""]))))
            }
            .buttonStyle(.link)
        } header: {
            Text("Conditions")
        }
    }

    // MARK: Actions

    private var actionsSection: some View {
        Section("Then") {
            Picker("Set the Category", selection: Binding(
                get: { categoryID },
                set: { if $0 == newCategoryTag { isNamingCategory = true } else { categoryID = $0 } }
            )) {
                Text("Don't change the Category").tag("")
                ForEach(model.categories) { category in
                    Label(category.name, systemImage: category.iconName).tag(category.id)
                }
                Divider()
                Text("New Category…").tag(newCategoryTag)
            }
            .newCategoryPrompt(isPresented: $isNamingCategory) { categoryID = $0.id }
            TextField("Add Tags", text: $tagsText, prompt: Text("e.g. #recurring, #vacation-2026"))
            TextField("Show the merchant as", text: $renameTo, prompt: Text("Leave blank to keep the name"))
            Picker("Exclude from Spend", selection: $exclude) {
                Text("No").tag(ExclusionReason?.none)
                ForEach(ExclusionReason.allCases, id: \.self) { reason in
                    Text("Yes, as \(reason.title)").tag(ExclusionReason?.some(reason))
                }
            }
            Toggle("Stop here: Rules further down don't run for these transactions", isOn: $stops)
        }
    }

    // MARK: Footer

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let problem {
                Text(problem).font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Button(isNew ? "Add Rule" : "Save") { model.saveRule(draft, editing: request.ruleID) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(problem != nil)
                Button("Cancel") { model.closeRuleEditor() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                if let id = request.ruleID, let rule = model.ruleList().first(where: { $0.id == id })?.rule {
                    Button("Delete…", role: .destructive) { onDelete(rule) }
                        .foregroundStyle(Theme.bad)
                }
            }
        }
        .padding(12)
    }

    /// A name from the first condition's first value, e.g. "Costco".
    static func suggestedName(_ conditions: [RuleCondition]) -> String {
        for condition in conditions {
            switch condition {
            case .merchantName(let match), .rawDescription(let match):
                switch match {
                case .isAnyOf(let values), .contains(let values), .startsWith(let values):
                    if let first = values.first(where: { !$0.isEmpty }) { return first }
                case .matchesPattern(let pattern):
                    if !pattern.isEmpty { return pattern }
                }
            default:
                continue
            }
        }
        return "New Rule"
    }
}

private struct PreviewKey: Hashable {
    var draft: RuleDraft
    var ruleID: String?
    var revision: Int
}

// MARK: - One condition

/// A condition being edited. Holds every field's input so switching the
/// field or test keeps what was typed; `condition` is nil until it is complete.
struct ConditionDraft: Identifiable, Hashable {
    enum Field: String, CaseIterable, Identifiable {
        case merchant, description, amount, account, day, kind
        var id: Self { self }
        var title: String {
            switch self {
            case .merchant: "Merchant"
            case .description: "Bank description"
            case .amount: "Amount"
            case .account: "Account"
            case .day: "Day"
            case .kind: "Kind"
            }
        }
    }

    enum TextTest: String, CaseIterable, Identifiable {
        case isAnyOf, contains, startsWith, matchesPattern
        var id: Self { self }
        var title: String {
            switch self {
            case .isAnyOf: "is any of"
            case .contains: "contains"
            case .startsWith: "starts with"
            case .matchesPattern: "matches pattern"
            }
        }
    }

    enum AmountTest: String, CaseIterable, Identifiable {
        case exactly, over, under, between
        var id: Self { self }
        var title: String {
            switch self {
            case .exactly: "is exactly"
            case .over: "is over"
            case .under: "is under"
            case .between: "is between"
            }
        }
    }

    let id = UUID()
    var field: Field = .merchant
    var textTest: TextTest = .contains
    /// Comma-separated values, or the pattern.
    var text = ""
    var amountTest: AmountTest = .over
    var amount = ""
    var amountHigh = ""
    var accountIDs: [String] = []
    var day: DayOfWeekMatch = .weekday
    var kinds: [TransactionKind] = [.purchase]

    init(_ condition: RuleCondition) {
        switch condition {
        case .merchantName(let match):
            field = .merchant
            setText(match)
        case .rawDescription(let match):
            field = .description
            setText(match)
        case .amount(let match):
            field = .amount
            switch match {
            case .exactly(let cents): (amountTest, amount) = (.exactly, Self.dollars(cents))
            case .over(let cents): (amountTest, amount) = (.over, Self.dollars(cents))
            case .under(let cents): (amountTest, amount) = (.under, Self.dollars(cents))
            case .between(let low, let high): (amountTest, amount, amountHigh) = (.between, Self.dollars(low), Self.dollars(high))
            }
        case .account(let ids):
            field = .account
            accountIDs = ids
        case .dayOfWeek(let match):
            field = .day
            day = match
        case .kind(let kinds):
            field = .kind
            self.kinds = kinds
        }
    }

    private mutating func setText(_ match: TextMatch) {
        switch match {
        case .isAnyOf(let values): (textTest, text) = (.isAnyOf, values.joined(separator: ", "))
        case .contains(let values): (textTest, text) = (.contains, values.joined(separator: ", "))
        case .startsWith(let values): (textTest, text) = (.startsWith, values.joined(separator: ", "))
        case .matchesPattern(let pattern): (textTest, text) = (.matchesPattern, pattern)
        }
    }

    /// The condition, or nil while it is incomplete.
    var condition: RuleCondition? {
        switch field {
        case .merchant: textMatch.map(RuleCondition.merchantName)
        case .description: textMatch.map(RuleCondition.rawDescription)
        case .amount: amountMatch.map(RuleCondition.amount)
        case .account: accountIDs.isEmpty ? nil : .account(isAnyOf: accountIDs)
        case .day: .dayOfWeek(day)
        case .kind: kinds.isEmpty ? nil : .kind(isAnyOf: kinds)
        }
    }

    private var textMatch: TextMatch? {
        if textTest == .matchesPattern {
            let pattern = text.trimmingCharacters(in: .whitespaces)
            return pattern.isEmpty ? nil : .matchesPattern(pattern)
        }
        let values = text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard !values.isEmpty else { return nil }
        switch textTest {
        case .isAnyOf: return .isAnyOf(values)
        case .contains: return .contains(values)
        case .startsWith: return .startsWith(values)
        case .matchesPattern: return nil
        }
    }

    private var amountMatch: AmountMatch? {
        guard let cents = Self.cents(amount) else { return nil }
        switch amountTest {
        case .exactly: return .exactly(cents)
        case .over: return .over(cents)
        case .under: return .under(cents)
        case .between: return Self.cents(amountHigh).map { .between(cents, $0) }
        }
    }

    /// "12.50" or "$1,212.50" → cents, through Decimal.
    static func cents(_ text: String) -> Int? {
        let cleaned = text.filter { $0.isNumber || $0 == "." }
        guard !cleaned.isEmpty, let value = Decimal(string: cleaned, locale: Locale(identifier: "en_US_POSIX")) else {
            return nil
        }
        var cents = value * 100
        var rounded = Decimal()
        NSDecimalRound(&rounded, &cents, 0, .plain)
        return NSDecimalNumber(decimal: rounded).intValue
    }

    static func dollars(_ cents: Int) -> String {
        String(format: "%d.%02d", cents / 100, abs(cents % 100))
    }
}

private struct ConditionRow: View {
    @Binding var condition: ConditionDraft
    let accounts: [Account]
    let onRemove: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Picker("Field", selection: $condition.field) {
                ForEach(ConditionDraft.Field.allCases) { Text($0.title).tag($0) }
            }
            .labelsHidden()
            .fixedSize()
            test
            Button(action: onRemove) { Image(systemName: "minus.circle") }
                .buttonStyle(.borderless)
                .help("Remove this condition")
        }
    }

    @ViewBuilder
    private var test: some View {
        switch condition.field {
        case .merchant, .description:
            Picker("Test", selection: $condition.textTest) {
                ForEach(ConditionDraft.TextTest.allCases) { Text($0.title).tag($0) }
            }
            .labelsHidden()
            .fixedSize()
            TextField("Value", text: $condition.text,
                      prompt: Text(condition.textTest == .matchesPattern ? "Regular expression" : "Separate with commas"))
                .labelsHidden()
        case .amount:
            Picker("Test", selection: $condition.amountTest) {
                ForEach(ConditionDraft.AmountTest.allCases) { Text($0.title).tag($0) }
            }
            .labelsHidden()
            .fixedSize()
            TextField("Amount", text: $condition.amount, prompt: Text("0.00")).labelsHidden()
            if condition.amountTest == .between {
                Text("and")
                TextField("Up to", text: $condition.amountHigh, prompt: Text("0.00")).labelsHidden()
            }
        case .account:
            Picker("Account", selection: Binding(
                get: { condition.accountIDs.first ?? "" },
                set: { condition.accountIDs = $0.isEmpty ? [] : [$0] }
            )) {
                Text("Choose an Account").tag("")
                ForEach(accounts) { Text("\($0.name) ••\($0.lastFour)").tag($0.id) }
            }
            .labelsHidden()
        case .day:
            Picker("Day", selection: $condition.day) {
                Text("is a weekday").tag(DayOfWeekMatch.weekday)
                Text("is on a weekend").tag(DayOfWeekMatch.weekend)
            }
            .labelsHidden()
        case .kind:
            Menu(condition.kinds.isEmpty ? "Choose kinds" : condition.kinds.map(Self.title).joined(separator: ", ")) {
                ForEach([TransactionKind.purchase, .refund, .cardPayment, .cashBack], id: \.self) { kind in
                    Toggle(Self.title(kind), isOn: Binding(
                        get: { condition.kinds.contains(kind) },
                        set: { isOn in
                            condition.kinds.removeAll { $0 == kind }
                            if isOn { condition.kinds.append(kind) }
                        }
                    ))
                }
            }
            .fixedSize()
        }
    }

    static func title(_ kind: TransactionKind) -> String {
        switch kind {
        case .purchase: "Purchase"
        case .refund: "Refund"
        case .cardPayment: "Card payment"
        case .cashBack: "Cash Back"
        }
    }
}

// MARK: - Preview

/// How many transactions the draft matches and a sample of what would
/// change (before → after), with a warning when a Rule higher up wins.
private struct RulePreviewView: View {
    let preview: RulePreview?
    let draft: RuleDraft
    let hasConditions: Bool

    var body: some View {
        if !hasConditions {
            Text("Add a condition to see what this Rule matches.").foregroundStyle(.secondary)
        } else if let preview {
            VStack(alignment: .leading, spacing: 6) {
                Text("Matches \(count(preview.matchCount)) in the Statements you've loaded.").fontWeight(.semibold)
                if !draft.isEnabled {
                    Text("This Rule is off, so it changes nothing.").foregroundStyle(.secondary)
                } else if preview.changeCount == 0 {
                    Text(draft.appliesTo == .futureStatementsOnly
                        ? "Only Statements you import from now on are affected. Nothing already imported changes."
                        : "Nothing would change.")
                        .foregroundStyle(.secondary)
                } else {
                    Text("\(count(preview.changeCount)) would change when you save:")
                    ForEach(preview.changes) { change in
                        ChangeRow(change: change)
                    }
                    if preview.changeCount > preview.changes.count {
                        Text("and \(preview.changeCount - preview.changes.count) more")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                if preview.higherRuleWinsCount > 0 {
                    Label("A Rule higher up the list already wins for \(count(preview.higherRuleWinsCount)): it sets the Category first or stops before this one runs. Move this Rule up if it should win.",
                          systemImage: "exclamationmark.triangle")
                        .foregroundStyle(Theme.warn)
                }
                if preview.setByHandCount > 0 {
                    Text("\(count(preview.setByHandCount)) you categorized by hand keep your choice.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        } else {
            ProgressView().controlSize(.small)
        }
    }

    private func count(_ n: Int) -> String { "\(n) transaction\(n == 1 ? "" : "s")" }
}

private struct ChangeRow: View {
    let change: RulePreviewChange

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(change.before.merchantName).fontWeight(.medium)
                Spacer()
                Text(change.amountCents.formattedAsCAD).monospacedDigit().foregroundStyle(.secondary)
            }
            Text(change.date.formatted).font(.caption).foregroundStyle(.secondary)
            Text(differences).font(.caption)
        }
        .padding(.vertical, 2)
    }

    private var differences: String {
        let before = change.before, after = change.after
        var parts: [String] = []
        if before.category != after.category { parts.append("\(before.category.name) → \(after.category.name)") }
        let added = after.tags.filter { !before.tags.contains($0) }
        let removed = before.tags.filter { !after.tags.contains($0) }
        if !added.isEmpty { parts.append(added.map { "+#\($0)" }.joined(separator: " ")) }
        if !removed.isEmpty { parts.append(removed.map { "−#\($0)" }.joined(separator: " ")) }
        if before.exclusion != after.exclusion {
            parts.append(after.exclusion.map { "Excluded (\($0.title))" } ?? "back in Spend")
        }
        if before.merchantName != after.merchantName { parts.append("shown as “\(after.merchantName)”") }
        return parts.joined(separator: " · ")
    }
}
