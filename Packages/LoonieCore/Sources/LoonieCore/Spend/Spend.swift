/// The one definition of Spend (CONTEXT.md): purchases minus Refunds, leaving
/// out transactions in a Transfer Category, Excluded transactions and Cash
/// Back. Every Spend figure in the Core (import results, the Statements list,
/// the Spend queries) is built from these SQL pieces, so changing what counts
/// means changing only this file.
///
/// Each piece reads a row of `transactions` aliased `alias`. Amounts are
/// signed CAD cents: purchases positive, Refunds negative, so summing the
/// amounts of the rows that count gives purchases minus Refunds.
enum Spend {
    /// An SQL condition: true when the transaction counts toward Spend.
    static func countsSQL(alias t: String = "t") -> String {
        """
        (\(t).kind IN ('purchase', 'refund') \
        AND \(t).is_excluded = 0 \
        AND COALESCE(\(t).category_id, 'uncategorized') NOT IN (SELECT id FROM categories WHERE is_transfer = 1))
        """
    }

    /// An SQL aggregate giving Spend in CAD cents, 0 when there are no rows.
    static func sumSQL(alias t: String = "t") -> String {
        "COALESCE(SUM(CASE WHEN \(countsSQL(alias: t)) THEN \(t).amount_cents ELSE 0 END), 0)"
    }

    /// An SQL expression for the calendar month (`YYYY-MM`) a transaction's
    /// Spend counts in: the month of its own date. (When Refunds are matched
    /// to their purchase, #20, a matched Refund counts in the purchase's month.)
    static func monthSQL(alias t: String = "t") -> String {
        "substr(\(t).txn_date, 1, 7)"
    }

    /// An SQL expression for the Category id a transaction's Spend counts in.
    static func categorySQL(alias t: String = "t") -> String {
        "COALESCE(\(t).category_id, 'uncategorized')"
    }
}
