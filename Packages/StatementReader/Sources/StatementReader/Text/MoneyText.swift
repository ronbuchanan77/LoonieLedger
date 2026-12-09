/// Amounts as Scotiabank prints them: "1,234.56", "$45.00", "12.30-".
enum MoneyText {
    /// The amount in cents, or nil if the text isn't an amount. Never goes
    /// through floating point.
    static func cents(_ text: String) -> Int? {
        var body = Substring(text)
        var negative = false
        if body.hasPrefix("-") { negative = true; body = body.dropFirst() }
        if body.hasSuffix("-") { negative = true; body = body.dropLast() }
        if body.hasPrefix("$") { body = body.dropFirst() }

        let parts = body.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2, parts[1].count == 2, parts[1].allSatisfy(\.isASCIIDigit) else { return nil }

        let whole = parts[0]
        let groups = whole.split(separator: ",", omittingEmptySubsequences: false)
        guard let first = groups.first, !first.isEmpty, first.count <= 3 || groups.count == 1,
              groups.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isASCIIDigit) }),
              groups.dropFirst().allSatisfy({ $0.count == 3 }) else { return nil }

        guard let dollars = Int(groups.joined()), let pennies = Int(parts[1]) else { return nil }
        let cents = dollars * 100 + pennies
        return negative ? -cents : cents
    }
}

extension Character {
    var isASCIIDigit: Bool { isASCII && isNumber }
}
