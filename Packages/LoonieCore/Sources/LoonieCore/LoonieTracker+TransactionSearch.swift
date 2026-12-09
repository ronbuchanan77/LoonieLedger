import Foundation
import GRDB

/// What the Transactions list is narrowed to. The default lists everything.
public struct TransactionFilter: Hashable, Sendable {
    public enum Show: Hashable, Sendable, CaseIterable {
        case all
        case uncategorized
        case transfers
        case excluded
        /// The Unmatched Refund to-do (see `unmatchedRefunds()`).
        case unmatchedRefunds
    }

    /// Matched against the merchant name, bank description, amount,
    /// Category name and #tags, ignoring case and accents. Blank matches
    /// everything.
    public var search: String
    public var show: Show
    /// Nil: every Account.
    public var accountID: String?
    /// Nil: every Category.
    public var categoryID: String?
    /// A Tag name (with or without `#`). Nil: any Tags or none.
    public var tag: String?
    /// Only the transactions this Statement added (an import's). Nil: every Statement.
    public var statementID: String?

    public init(search: String = "", show: Show = .all, accountID: String? = nil, categoryID: String? = nil,
                tag: String? = nil, statementID: String? = nil) {
        self.search = search
        self.show = show
        self.accountID = accountID
        self.categoryID = categoryID
        self.tag = tag
        self.statementID = statementID
    }
}

extension LoonieTracker {
    /// The transactions that pass `filter`, newest first.
    public func transactions(matching filter: TransactionFilter) throws -> [TransactionListItem] {
        let search = SearchText(filter.search)
        let statementIDs = try filter.statementID.map { id in
            try database.read { db in try Self.transactionIDs(addedByStatement: id, in: db) }
        }
        let unmatchedRefunds = filter.show == .unmatchedRefunds ? Set(try unmatchedRefunds().map(\.id)) : []
        return try transactions().filter { item in
            switch filter.show {
            case .all: break
            case .uncategorized: guard item.category.id == Category.uncategorizedID else { return false }
            case .transfers: guard item.category.isTransfer else { return false }
            case .excluded: guard item.exclusion != nil else { return false }
            case .unmatchedRefunds: guard unmatchedRefunds.contains(item.id) else { return false }
            }
            if let accountID = filter.accountID, item.accountID != accountID { return false }
            if let categoryID = filter.categoryID, item.category.id != categoryID { return false }
            if let tag = filter.tag.map(TagName.cleaned), !item.tags.contains(tag) { return false }
            if let statementIDs, !statementIDs.contains(item.id) { return false }
            return search.matches(item)
        }
    }

    /// One listed transaction, or nil if there is none with this id.
    public func transaction(id: String) throws -> TransactionListItem? {
        try database.read { db in try Self.listItems(in: db, id: id).first }
    }
}

/// A search typed in the Transactions screen.
private struct SearchText {
    private let folded: String
    /// The search read as an amount: "$1,234.56" → "1234.56".
    private let amount: String?

    init(_ text: String) {
        folded = Self.fold(text.trimmingCharacters(in: .whitespacesAndNewlines))
        let digits = folded.filter { !"$,-".contains($0) }
        amount = !digits.isEmpty && digits.allSatisfy({ $0.isNumber || $0 == "." }) ? digits : nil
    }

    func matches(_ item: TransactionListItem) -> Bool {
        guard !folded.isEmpty else { return true }
        let fields = [item.merchantName, item.rawDescription, item.category.name] + item.tags.map { "#" + $0 }
        if fields.contains(where: { Self.fold($0).contains(folded) }) {
            return true
        }
        guard let amount else { return false }
        let cents = abs(item.amountCents)
        return String(format: "%d.%02d", cents / 100, cents % 100).contains(amount)
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}
