import GRDB
import StatementReader

/// One row of the Transactions list.
public struct TransactionListItem: Identifiable, Hashable, Sendable {
    public var id: String
    public var date: CalendarDate
    /// The description exactly as the bank printed it.
    public var rawDescription: String
    /// The cleaned merchant name, or the name a Rule or the user gave it.
    public var merchantName: String
    /// Signed CAD cents: positive is money going out.
    public var amountCents: Int
    /// The amount as printed in another currency (USD), when it was converted.
    public var originalAmount: OriginalAmount?
    public var kind: TransactionKind
    public var accountName: String
    public var accountLastFour: String
    public var category: Category
    /// Why it has its Category.
    public var categorySource: CategorySource
    /// Every Rule that matched, top to bottom.
    public var matchedRules: [RuleReference]
    /// Tag names, alphabetical.
    public var tags: [String]
    /// Nil unless Excluded.
    public var exclusion: Exclusion?
}

/// Why a transaction has its Category.
public enum CategorySource: Hashable, Sendable {
    case rule(RuleReference)
    case setByHand
    /// No Rule set one, so it is Uncategorized.
    case noRule
}

/// Why a transaction is left out of Spend, and who said so.
public struct Exclusion: Hashable, Sendable {
    public var reason: ExclusionReason
    public var note: String?
    public var by: ExcludedBy

    public init(reason: ExclusionReason, note: String?, by: ExcludedBy) {
        self.reason = reason
        self.note = note
        self.by = by
    }
}

public enum ExcludedBy: Hashable, Sendable {
    case rule(RuleReference)
    case hand
}

extension LoonieTracker {
    /// Every transaction, newest first. Transactions on the same day are
    /// listed in reverse of the order the Statement printed them.
    public func transactions() throws -> [TransactionListItem] {
        try database.read { db in
            let ruleNames = Dictionary(
                try Row.fetchAll(db, sql: "SELECT id, name FROM rules").map { ($0["id"] as String, $0["name"] as String) },
                uniquingKeysWith: { first, _ in first }
            )
            let reference = { (id: String?) -> RuleReference? in
                id.flatMap { id in ruleNames[id].map { RuleReference(id: id, name: $0) } }
            }
            var tagsByTransaction: [String: [String]] = [:]
            for row in try Row.fetchAll(db, sql: """
                SELECT tt.transaction_id, g.name FROM transaction_tags tt JOIN tags g ON g.id = tt.tag_id ORDER BY g.name
                """) {
                tagsByTransaction[row["transaction_id"], default: []].append(row["name"])
            }

            return try Row.fetchAll(db, sql: """
                SELECT t.id, t.txn_date, t.raw_description, t.merchant_name, t.amount_cents, t.kind,
                       t.original_amount_cents, t.original_currency,
                       t.category_rule_id, t.is_manual_override, t.matched_rule_ids_json,
                       t.is_excluded, t.exclusion_reason, t.exclusion_note, t.exclusion_rule_id,
                       a.name AS account_name, a.last_four,
                       c.id AS c_id, c.name AS c_name, c.color_hex AS c_color_hex, c.icon_name AS c_icon_name,
                       c.is_transfer AS c_is_transfer, c.is_deletable AS c_is_deletable
                FROM transactions t
                JOIN accounts a ON a.id = t.account_id
                JOIN statements s ON s.id = t.statement_id
                JOIN categories c ON c.id = COALESCE(t.category_id, 'uncategorized')
                ORDER BY t.txn_date DESC, s.imported_at DESC, s.id, t.statement_position DESC
                """
            ).map { row in
                let id: String = row["id"]
                let categorySource: CategorySource = if row["is_manual_override"] {
                    .setByHand
                } else if let rule = reference(row["category_rule_id"]) {
                    .rule(rule)
                } else {
                    .noRule
                }
                var exclusion: Exclusion?
                if row["is_excluded"], let reason = (row["exclusion_reason"] as String?).flatMap(ExclusionReason.init(rawValue:)) {
                    let ruleID: String? = row["exclusion_rule_id"]
                    exclusion = Exclusion(
                        reason: reason,
                        note: row["exclusion_note"],
                        by: ruleID == nil ? .hand : .rule(reference(ruleID) ?? RuleReference(id: ruleID!, name: ""))
                    )
                }
                return TransactionListItem(
                    id: id,
                    date: CalendarDate(iso: row["txn_date"])!,
                    rawDescription: row["raw_description"],
                    merchantName: row["merchant_name"],
                    amountCents: row["amount_cents"],
                    originalAmount: Self.originalAmount(cents: row["original_amount_cents"], currency: row["original_currency"]),
                    kind: TransactionKind(rawValue: row["kind"]) ?? .purchase,
                    accountName: row["account_name"],
                    accountLastFour: row["last_four"],
                    category: Category(
                        id: row["c_id"], name: row["c_name"], colorHex: row["c_color_hex"],
                        iconName: row["c_icon_name"], isTransfer: row["c_is_transfer"], isDeletable: row["c_is_deletable"]
                    ),
                    categorySource: categorySource,
                    matchedRules: RuleConditionsJSON.decodeTags(row["matched_rule_ids_json"]).compactMap(reference),
                    tags: tagsByTransaction[id] ?? [],
                    exclusion: exclusion
                )
            }
        }
    }

    private static func originalAmount(cents: Int?, currency: String?) -> OriginalAmount? {
        guard let cents, let currency else { return nil }
        return OriginalAmount(cents: cents, currency: currency)
    }
}
