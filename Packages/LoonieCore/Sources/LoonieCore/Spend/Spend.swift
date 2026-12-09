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
        "(\(wouldCountSQL(alias: t)) AND \(t).is_excluded = 0)"
    }

    /// An SQL condition: true when the transaction is Excluded but would
    /// otherwise count toward Spend. The Excluded totals add up these, so
    /// they say how much Excluding took out of Spend.
    static func excludedSQL(alias t: String = "t") -> String {
        "(\(wouldCountSQL(alias: t)) AND \(t).is_excluded = 1)"
    }

    /// Counts toward Spend unless Excluded: a purchase or Refund outside the
    /// Transfer Categories (for a matched Refund, its purchase's Category).
    /// Cash Back is never counted.
    private static func wouldCountSQL(alias t: String) -> String {
        """
        (\(t).kind IN ('purchase', 'refund') \
        AND \(categorySQL(alias: t)) NOT IN (SELECT id FROM categories WHERE is_transfer = 1))
        """
    }

    /// An SQL aggregate giving Spend in CAD cents, 0 when there are no rows.
    static func sumSQL(alias t: String = "t") -> String {
        "COALESCE(SUM(CASE WHEN \(countsSQL(alias: t)) THEN \(t).amount_cents ELSE 0 END), 0)"
    }

    /// An SQL expression for the calendar month (`YYYY-MM`) a transaction's
    /// Spend counts in: the month of its own date, or for a matched Refund
    /// the month of the purchase it is matched to.
    static func monthSQL(alias t: String = "t") -> String {
        """
        COALESCE((SELECT substr(rp.txn_date, 1, 7) FROM transactions rp WHERE rp.id = \(t).refund_of_transaction_id), \
        substr(\(t).txn_date, 1, 7))
        """
    }

    /// An SQL expression for the Category id a transaction's Spend counts in:
    /// its own, or for a matched Refund its purchase's.
    static func categorySQL(alias t: String = "t") -> String {
        """
        COALESCE((SELECT COALESCE(rp.category_id, 'uncategorized') FROM transactions rp \
        WHERE rp.id = \(t).refund_of_transaction_id), COALESCE(\(t).category_id, 'uncategorized'))
        """
    }
}
