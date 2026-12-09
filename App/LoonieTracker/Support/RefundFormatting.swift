import Foundation
import LoonieCore

extension EarlierMonthRefunds {
    /// e.g. "1 Refund matched to a March purchase: Shopping, March −$200.00".
    var summary: String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let monthName = calendar.date(from: DateComponents(year: month.year, month: month.month, day: 1))?
            .formatted(.dateTime.month(.wide)) ?? month.iso
        let article = "AEIOU".contains(monthName.prefix(1).uppercased()) ? "an" : "a"
        let refunds = refundCount == 1 ? "1 Refund" : "\(refundCount) Refunds"
        let purchases = refundCount == 1 ? "\(article) \(monthName) purchase" : "\(monthName) purchases"
        return "\(refunds) matched to \(purchases): \(category.name), \(monthName) \(amountCents.formattedAsCAD)"
    }
}

extension RefundLink {
    /// e.g. "Refunded $200.00 on Apr 3, 2026".
    var refundedSummary: String {
        "Refunded \(amountCents.formattedAsCAD) on \(date.formatted)"
    }
}
