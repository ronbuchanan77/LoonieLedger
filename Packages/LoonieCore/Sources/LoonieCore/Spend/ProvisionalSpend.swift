/// A stand-in for Spend until the full definition lands (#13): a simple sum of
/// purchases. It does not yet subtract refunds or leave out Transfers,
/// Excluded transactions or Cash Back. Import results and the Statements list
/// use it; replace this one place when the real Spend calculation arrives.
enum ProvisionalSpend {
    /// An SQL aggregate over rows of `transactions` (aliased `alias`), giving
    /// Spend in CAD cents, 0 when there are no rows.
    static func sumSQL(alias: String = "t") -> String {
        "COALESCE(SUM(CASE WHEN \(alias).kind = 'purchase' THEN \(alias).amount_cents ELSE 0 END), 0)"
    }
}
