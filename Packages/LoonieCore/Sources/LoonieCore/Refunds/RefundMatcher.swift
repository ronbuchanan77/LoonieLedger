import Foundation
import StatementReader

/// Matches Refunds to the purchases they belong to (LoonieLedger.md §3.2).
/// Pure: the Core reads the candidates from the database and stores the
/// matches it returns.
///
/// A Refund matches a purchase on the same Credit Card with the same cleaned
/// merchant name, dated within the 120 days before it (the same day counts),
/// with at least the Refund's amount still unrefunded. An exact amount is
/// preferred, then the most recent purchase. Refunds are matched oldest
/// first, so each sees what earlier Refunds have already used up.
struct RefundMatcher {
    static let windowDays = 120

    struct Purchase: Sendable {
        var id: String
        var accountID: String
        var merchant: String
        var date: CalendarDate
        /// Printed order on its Statement, to break ties between same-day purchases.
        var position: Int
        /// Positive CAD cents.
        var amountCents: Int
        /// Positive CAD cents already refunded by matched Refunds.
        var refundedCents: Int

        var remainingCents: Int { amountCents - refundedCents }
    }

    struct Refund: Sendable {
        var id: String
        var accountID: String
        var merchant: String
        var date: CalendarDate
        var position: Int
        /// Positive CAD cents.
        var amountCents: Int
    }

    var purchases: [Purchase]

    /// The purchase each Refund is matched to, keyed by Refund id. Refunds
    /// with no match are left out.
    mutating func match(_ refunds: [Refund]) -> [String: String] {
        var matches: [String: String] = [:]
        for refund in refunds.sorted(by: { ($0.date, $0.position) < ($1.date, $1.position) }) {
            guard let index = bestPurchase(for: refund) else { continue }
            purchases[index].refundedCents += refund.amountCents
            matches[refund.id] = purchases[index].id
        }
        return matches
    }

    private func bestPurchase(for refund: Refund) -> Int? {
        let earliest = Self.day(refund.date) - Self.windowDays
        let candidates = purchases.indices.filter { index in
            let purchase = purchases[index]
            let day = Self.day(purchase.date)
            return purchase.accountID == refund.accountID
                && !purchase.merchant.isEmpty && purchase.merchant == refund.merchant
                && purchase.date <= refund.date && day >= earliest
                && purchase.remainingCents >= refund.amountCents
        }
        return candidates.max { a, b in
            let pa = purchases[a], pb = purchases[b]
            return (pa.amountCents == refund.amountCents ? 1 : 0, pa.date, pa.position)
                < (pb.amountCents == refund.amountCents ? 1 : 0, pb.date, pb.position)
        }
    }

    /// Days since 1970-01-01 (proleptic Gregorian), for counting days between dates.
    static func day(_ date: CalendarDate) -> Int {
        // Days-from-civil (Howard Hinnant).
        let y = date.month <= 2 ? date.year - 1 : date.year
        let era = (y >= 0 ? y : y - 399) / 400
        let yearOfEra = y - era * 400
        let m = date.month
        let dayOfYear = (153 * (m > 2 ? m - 3 : m + 9) + 2) / 5 + date.day - 1
        let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        return era * 146_097 + dayOfEra - 719_468
    }
}
