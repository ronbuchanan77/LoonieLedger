import Foundation
import LoonieCore

extension Int {
    /// Cents as Canadian dollars, e.g. 121005 → "$1,210.05". Goes through
    /// Decimal, never floating point.
    var formattedAsCAD: String {
        (Decimal(self) / 100).formatted(.currency(code: "CAD"))
    }
}

extension CalendarDate {
    /// e.g. "Feb 3, 2026", in the user's locale.
    var formatted: String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        guard let date = calendar.date(from: DateComponents(year: year, month: month, day: day)) else { return iso }
        return date.formatted(date: .abbreviated, time: .omitted)
    }
}
