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

    /// Every "Month Day, Year" date in the text, in order.
    static func fullDates(in text: String) -> [CalendarDate] {
        let tokens = tokens(in: text)
        var dates: [CalendarDate] = []
        var index = 0
        while index + 2 < tokens.count {
            if let month = month(tokens[index]),
               let day = Int(tokens[index + 1]), (1...31).contains(day),
               let year = Int(tokens[index + 2]), tokens[index + 2].count == 4 {
                dates.append(CalendarDate(year: year, month: month, day: day))
                index += 3
            } else {
                index += 1
            }
        }
        return dates
    }

    /// Gives a month and day printed without a year its year, from the
    /// statement period it falls in (a Dec–Jan period spans two years).
    static func date(month: Int, day: Int, within start: CalendarDate, _ end: CalendarDate) -> CalendarDate {
        let year = (start.year == end.year || month >= start.month) ? start.year : end.year
        return CalendarDate(year: year, month: month, day: day)
    }

    private static func tokens(in text: String) -> [Substring] {
        text.split(whereSeparator: { $0 == " " || $0 == "," })
    }
}
