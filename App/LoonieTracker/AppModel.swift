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
    private(set) var isImporting = false
    /// One line per file from the most recent import.
    private(set) var importResults: [ImportResultLine] = []
    private(set) var loadError: String?

    init(tracker: LoonieTracker?, launchError: String? = nil) {
        self.tracker = tracker
        self.launchError = launchError
        reload()
    }

    /// Opens the database in Application Support.
    static func launch() -> AppModel {
        do {
            return AppModel(tracker: try LoonieTracker(databaseAt: LoonieTracker.defaultDatabaseURL()))
        } catch {
            return AppModel(tracker: nil, launchError: "LoonieTracker couldn't open its database: \(error.localizedDescription)")
        }
    }

    func reload() {
        guard let tracker else { return }
        do {
            transactions = try tracker.transactions()
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
    }

    /// Imports each PDF in turn, off the main thread, then refreshes.
    func importPDFs(_ urls: [URL]) async {
        guard let tracker, !urls.isEmpty else { return }
        isImporting = true
        var results: [ImportResultLine] = []
        for url in urls {
            let outcome = await Task.detached { try tracker.importStatementPDF(at: url) }.result
            results.append(ImportResultLine(fileName: url.lastPathComponent, outcome: outcome))
        }
        importResults = results
        isImporting = false
        reload()
    }

    func dismissImportResults() { importResults = [] }
}

struct ImportResultLine: Identifiable {
    let id = UUID()
    let fileName: String
    let outcome: Result<PDFImportOutcome, any Error>

    var succeeded: Bool {
        if case .success(.imported) = outcome { true } else { false }
    }

    var message: String {
        switch outcome {
        case .success(.imported(let statement)):
            let count = statement.transactionsAdded
            return "\(fileName): \(statement.account.name) ••\(statement.account.lastFour), "
                + "\(statement.periodStart.formatted) – \(statement.periodEnd.formatted), "
                + "\(count) transaction\(count == 1 ? "" : "s") added"
        case .success(.couldNotBeRead(let reason)):
            return "\(fileName) could not be read. \(reason)"
        case .failure(let error):
            return "\(fileName) could not be imported: \(error.localizedDescription)"
        }
    }
}
