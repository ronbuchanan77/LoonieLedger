import Foundation
import LoonieCore
import Observation

/// The app's state, shared by every screen. Everything it knows comes from
/// the Core (`LoonieTracker`); it never touches the database or PDFs itself.
@MainActor
@Observable
final class AppModel {
    /// Nil only if the database couldn't be opened (see `launchError`).
    let tracker: LoonieTracker?
    let launchError: String?

    private(set) var transactions: [TransactionListItem] = []
    private(set) var categories: [LoonieCore.Category] = []
    private(set) var accounts: [Account] = []
    private(set) var statements: [StatementListItem] = []
    private(set) var coverage = StatementCoverage(months: [], accounts: [])
    /// One entry per file from the current or most recent import.
    private(set) var importQueue: [ImportItem] = []
    private(set) var loadError: String?
    /// Set to show the Choose PDFs… panel (from a button or File › Import Statements).
    var isChoosingPDFs = false
    /// The screen shown beside the sidebar. The app opens on Spend.
    var selectedScreen: AppScreen? = .spend
    /// The Rule open in the Rules screen's editor, if any (see `AppModel+Rules.swift`).
    var ruleEditor: RuleEditorRequest?
    /// "Do the same for every <merchant>?", offered after a hand Category
    /// change (see `AppModel+TeachFromTransaction.swift`).
    var teachingOffer: TeachingOffer?
    /// Goes up every time the data is reloaded, so screens that query the
    /// Core themselves (Spend) know to query again.
    private(set) var revision = 0

    var isImporting: Bool { importQueue.contains { !$0.isFinished } }

    init(tracker: LoonieTracker?, launchError: String? = nil) {
        self.tracker = tracker
        self.launchError = launchError
        reload()
    }

    /// Opens the database in Application Support, or the one given with the
    /// `-databasePath <file>` launch argument, starting on the screen given
    /// with `-screen <name>` if there is one (for demos and screenshots).
    static func launch() -> AppModel {
        do {
            let url = try UserDefaults.standard.string(forKey: "databasePath")
                .map { URL(fileURLWithPath: $0) } ?? LoonieTracker.defaultDatabaseURL()
            let model = AppModel(tracker: try LoonieTracker(databaseAt: url))
            if let screen = UserDefaults.standard.string(forKey: "screen").flatMap(AppScreen.init(rawValue:)) {
                model.selectedScreen = screen
            }
            return model
        } catch {
            return AppModel(tracker: nil, launchError: "LoonieTracker couldn't open its database: \(error.localizedDescription)")
        }
    }

    func reload() {
        guard let tracker else { return }
        do {
            transactions = try tracker.transactions()
            categories = try tracker.categories()
            accounts = try tracker.accounts()
            statements = try tracker.statements()
            coverage = try tracker.statementCoverage(months: 12, endingWith: .containing(.now))
            loadError = nil
            revision += 1
        } catch {
            loadError = error.localizedDescription
        }
    }

    /// Imports each PDF in turn, off the main thread, showing each file's
    /// progress and then its result. Files given while an import is running
    /// join the end of the queue.
    func importPDFs(_ urls: [URL]) async {
        guard let tracker, !urls.isEmpty else { return }
        let alreadyRunning = isImporting
        if !alreadyRunning { importQueue = [] }
        importQueue += urls.map { ImportItem(url: $0) }
        guard !alreadyRunning else { return }

        while let index = importQueue.firstIndex(where: { if case .waiting = $0.state { true } else { false } }) {
            let url = importQueue[index].url
            importQueue[index].state = .reading
            let outcome = await Task.detached {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                return try tracker.importStatementPDF(at: url)
            }.result
            importQueue[index].state = .finished(outcome)
            reload()
        }
        reviewWhatTheImportAdded()
    }

    /// Once the whole batch has finished (including files that joined it
    /// while it ran), opens one review of everything it added, grouped by
    /// Statement. Nothing added, nothing to review.
    private func reviewWhatTheImportAdded() {
        let added = importQueue.compactMap { item -> ImportedStatement? in
            if case .finished(.success(.added(let statement))) = item.state { statement } else { nil }
        }
        let ids = Set(((try? tracker?.importReview(forStatements: added.map(\.statementID))) ?? []).map(\.statementID))
        let toReview = added.filter { ids.contains($0.statementID) }
        if !toReview.isEmpty { importReviewRequest = ImportReviewRequest(statements: toReview) }
    }

    func dismissImportResults() {
        if !isImporting { importQueue = [] }
    }

    func removeStatement(_ statement: StatementListItem) {
        guard let tracker else { return }
        do {
            try tracker.removeStatement(id: statement.id)
            reload()
        } catch {
            loadError = "Couldn't remove \(statement.fileName): \(error.localizedDescription)"
        }
    }

    // MARK: Transactions (search, filters and hand edits)

    /// The transactions passing `filter`, newest first.
    func transactions(matching filter: TransactionFilter) -> [TransactionListItem] {
        guard let tracker else { return [] }
        // Reading `transactions` makes views re-query whenever data changes.
        _ = transactions
        return (try? tracker.transactions(matching: filter)) ?? []
    }

    func whyCategory(for transaction: TransactionListItem) -> CategoryExplanation? {
        _ = transactions
        return try? tracker?.whyCategory(forTransaction: transaction.id)
    }

    /// Sets the Category by hand on every transaction in `ids`. Returns
    /// whether it worked.
    @discardableResult
    func setCategory(_ categoryID: String, for ids: [String]) -> Bool {
        edit("Couldn't set the Category") { try $0.setCategory(categoryID, forTransactions: ids) }
    }

    /// "Go back to what the Rules say".
    func resetCategory(for id: String) {
        edit("Couldn't go back to what the Rules say") { try $0.resetCategory(forTransaction: id) }
    }

    func setMerchantName(_ name: String, for id: String) {
        edit("Couldn't rename the merchant") { try $0.setMerchantName(name, forTransaction: id) }
    }

    func setNote(_ note: String, for id: String) {
        edit("Couldn't save the note") { try $0.setNote(note, forTransaction: id) }
    }

    // MARK: Excluding

    /// Excludes every transaction in `ids` with one reason and note.
    func exclude(_ ids: [String], reason: ExclusionReason, note: String) {
        edit("Couldn't Exclude") { try $0.exclude(transactions: ids, reason: reason, note: note) }
    }

    /// Puts every transaction in `ids` back into Spend.
    func putBack(_ ids: [String]) {
        edit("Couldn't put it back") { try $0.putBack(transactions: ids) }
    }

    /// Everything Excluded, newest month first.
    func excludedMonths() -> [ExcludedMonth] {
        _ = transactions
        return (try? tracker?.excludedTransactions()) ?? []
    }

    // MARK: Tags

    /// Every Tag with its Spend and count, largest Spend first.
    func tagSummaries() -> [TagSummary] {
        _ = transactions
        return (try? tracker?.tagSummaries()) ?? []
    }

    /// Adds a Tag by hand to every transaction in `ids`.
    func addTag(_ name: String, to ids: [String]) {
        edit("Couldn't add the Tag") { try $0.addTag(name, toTransactions: ids) }
    }

    func removeTag(_ name: String, from id: String) {
        edit("Couldn't remove the Tag") { try $0.removeTag(name, fromTransaction: id) }
    }

    /// Renames a Tag on every transaction and in every Rule. Returns its new
    /// name, or nil if it couldn't be renamed.
    @discardableResult
    func renameTag(_ name: String, to newName: String) -> String? {
        var renamed: String?
        edit("Couldn't rename the Tag") { renamed = try $0.renameTag(name, to: newName) }
        return renamed
    }

    /// Removes a Tag from every transaction (and from the Rules that add it).
    func deleteTag(_ name: String) {
        edit("Couldn't remove the Tag") { try $0.deleteTag(name) }
    }

    // MARK: Review after import and work trips

    /// A filter for the Transactions screen to take up next time it shows
    /// (set by the import result's Uncategorized link).
    var pendingTransactionFilter: TransactionFilter?

    /// The review sheet to show: opened when an import finishes, or by an
    /// added Statement's Review… link.
    var importReviewRequest: ImportReviewRequest?

    /// What each Statement in `ids` added, in that order, leaving out ones
    /// that added nothing.
    func importReviews(forStatements ids: [String]) -> [ImportReview] {
        _ = transactions
        return (try? tracker?.importReview(forStatements: ids)) ?? []
    }

    /// What the Statement `id` added, for review after its import.
    func importReview(forStatement id: String) -> ImportReview? {
        _ = transactions
        return try? tracker?.importReview(forStatement: id)
    }

    /// Opens Transactions showing the Uncategorized ones Statement `id` added.
    func showUncategorized(addedByStatement id: String) {
        pendingTransactionFilter = TransactionFilter(show: .uncategorized, statementID: id)
        selectedScreen = .transactions
    }

    /// One Account's transactions from `from` through `to`, newest first.
    func transactions(inAccount accountID: String, from: CalendarDate, to: CalendarDate) -> [TransactionListItem] {
        _ = transactions
        return (try? tracker?.transactions(inAccount: accountID, from: from, to: to)) ?? []
    }

    /// Excludes `ids` as Work expense with the trip name as the note.
    func markWorkTrip(named name: String, _ ids: [String]) {
        edit("Couldn't mark the work trip") { try $0.markWorkTrip(named: name, transactions: ids) }
    }

    // MARK: Refunds

    /// A Refund's match, or a purchase's Refunds; nil for anything else.
    func refundStatus(for id: String) -> RefundStatus? {
        _ = transactions
        return try? tracker?.refundStatus(forTransaction: id)
    }

    /// The purchases a Refund could be matched to by hand.
    func refundMatchCandidates(for refundID: String) -> [TransactionListItem] {
        _ = transactions
        return (try? tracker?.refundMatchCandidates(forRefund: refundID)) ?? []
    }

    /// The Unmatched Refund to-do.
    func unmatchedRefunds() -> [TransactionListItem] {
        _ = transactions
        return (try? tracker?.unmatchedRefunds()) ?? []
    }

    /// Change match.
    func matchRefund(_ refundID: String, toPurchase purchaseID: String) {
        edit("Couldn't change the match") { try $0.matchRefund(refundID, toPurchase: purchaseID) }
    }

    /// Not a refund for this.
    func unmatchRefund(_ refundID: String) {
        edit("Couldn't unmatch the Refund") { try $0.unmatchRefund(refundID) }
    }

    /// Runs a change through the Core, then reloads; shows `failure` if it
    /// fails. Returns whether it worked.
    @discardableResult
    func edit(_ failure: String, _ change: (LoonieTracker) throws -> Void) -> Bool {
        guard let tracker else { return false }
        do {
            try change(tracker)
            reload()
            return true
        } catch {
            loadError = "\(failure): \(error.localizedDescription)"
            return false
        }
    }
}

/// Which added Statements the import review sheet lists.
struct ImportReviewRequest: Identifiable {
    let id = UUID()
    let statements: [ImportedStatement]
}

/// One file in an import, from waiting through to its result.
struct ImportItem: Identifiable {
    enum State {
        case waiting
        case reading
        case finished(Result<ImportOutcome, any Error>)
    }

    let id = UUID()
    let url: URL
    var state: State = .waiting

    var fileName: String { url.lastPathComponent }

    var isFinished: Bool {
        if case .finished = state { true } else { false }
    }

    enum Kind { case inProgress, added, skipped, failed }

    var kind: Kind {
        switch state {
        case .waiting, .reading: .inProgress
        case .finished(.success(.added)): .added
        case .finished(.success(.skippedAsDuplicate)): .skipped
        case .finished: .failed
        }
    }

    /// What happened, as a sentence under the file name.
    var message: String {
        switch state {
        case .waiting:
            return "Waiting…"
        case .reading:
            return "Reading pages and checking for duplicates…"
        case .finished(.success(.added(let statement))):
            let count = statement.transactionsAdded
            return "Added: \(statement.account.name) ••\(statement.account.lastFour), "
                + "\(statement.periodStart.formatted) – \(statement.periodEnd.formatted), "
                + "\(count) transaction\(count == 1 ? "" : "s"), "
                + "\(statement.spendCents.formattedAsCAD) Spend"
                + statement.refundsInEarlierMonths.map { "\n" + $0.summary }.joined()
        case .finished(.success(.skippedAsDuplicate)):
            return "Skipped: this Statement was already imported."
        case .finished(.success(.couldNotBeRead(let reason))):
            return "Could not be read. \(reason)"
        case .finished(.failure(let error)):
            return "Could not be imported: \(error.localizedDescription)"
        }
    }
}
