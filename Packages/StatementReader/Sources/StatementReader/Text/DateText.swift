/// Dates as Scotiabank prints them: "Feb 3", "February 3, 2026".
enum DateText {
    /// Month number for "Feb", "Feb.", "February" (any case).
    static func month(_ word: some StringProtocol) -> Int? {
        let letters = word.lowercased().filter(\.isLetter)
        guard letters.count >= 3, letters.count == word.filter({ $0 != "." }).count else { return nil }
        let names = ["january", "february", "march", "april", "may", "june", "july",
                     "august", "september", "october", "november", "december"]
        guard let index = names.firstIndex(where: { $0.hasPrefix(letters) }) else { return nil }
        return index + 1
    }

    /// "Feb 3" → (2, 3).
    static func monthDay(_ text: String) -> (month: Int, day: Int)? {
        let tokens = tokens(in: text)
        guard tokens.count == 2, let month = month(tokens[0]),
              let day = Int(tokens[1]), (1...31).contains(day) else { return nil }
        return (month, day)
    }

    /// The first "Month Day" in the text, e.g. the transaction date in
    /// "001 Nov 15 Nov 17" (a reference number, then two dates).
    static func firstMonthDay(in text: String) -> (month: Int, day: Int)? {
        printedDates(in: text).first.map { ($0.month, $0.day) }
    }

    /// The first statement period in the text: two dates in a row, the second
    /// with its year ("Feb 1, 2026 to Feb 28, 2026"). The first may leave its
    /// year off ("Dec 15 to Jan 14, 2026"); it then takes the year that puts
    /// it on or before the end.
    static func period(in text: String) -> (start: CalendarDate, end: CalendarDate)? {
        let dates = printedDates(in: text)
        for (first, second) in zip(dates, dates.dropFirst()) {
            guard let endYear = second.year else { continue }
            let end = CalendarDate(year: endYear, month: second.month, day: second.day)
            var start = CalendarDate(year: first.year ?? endYear, month: first.month, day: first.day)
            if first.year == nil, start > end { start.year -= 1 }
            if start <= end { return (start, end) }
        }
        return nil
    }

    /// Gives a month and day printed without a year its year, from the
    /// statement period: the year that puts the date inside the period, or
    /// closest to it for a date printed just outside. A Dec–Jan period spans
    /// two years.
    static func date(month: Int, day: Int, within start: CalendarDate, _ end: CalendarDate) -> CalendarDate {
        let candidates = (start.year - 1...end.year + 1).map { CalendarDate(year: $0, month: month, day: day) }
        func distance(_ date: CalendarDate) -> Int {
            max(0, dayNumber(start) - dayNumber(date), dayNumber(date) - dayNumber(end))
        }
        // Earliest year wins a tie; `min` keeps the first of equal elements.
        return candidates.min { distance($0) < distance($1) }!
    }

    /// A number that grows with the date, about one per day: enough to
    /// compare how far apart dates are.
    private static func dayNumber(_ date: CalendarDate) -> Int {
        date.year * 372 + (date.month - 1) * 31 + date.day
    }

    /// Every "Month Day" in the text, with the year when one follows.
    private static func printedDates(in text: String) -> [(month: Int, day: Int, year: Int?)] {
        let tokens = tokens(in: text)
        var dates: [(month: Int, day: Int, year: Int?)] = []
        var index = 0
        while index + 1 < tokens.count {
            guard let month = month(tokens[index]),
                  let day = Int(tokens[index + 1]), (1...31).contains(day) else {
                index += 1
                continue
            }
            if index + 2 < tokens.count, tokens[index + 2].count == 4, let year = Int(tokens[index + 2]) {
                dates.append((month, day, year))
                index += 3
            } else {
                dates.append((month, day, nil))
                index += 2
            }
        }
        return dates
    }

    private static func tokens(in text: String) -> [Substring] {
        text.split(whereSeparator: { $0 == " " || $0 == "," })
    }
}
