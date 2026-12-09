import Foundation

/// Turns a bank description into a clean merchant name:
/// `LOBLAWS #1032 TORONTO ON` → `Loblaws`, `SQ *THE WREN BISTRO` →
/// `The Wren Bistro`. The raw description is always kept as well.
enum MerchantName {
    static func cleaned(_ rawDescription: String) -> String {
        var text = rawDescription.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        text = removingBankPrefix(text)

        if let known = knownMerchant(text) { return known }

        var processorName: String?
        if let (processor, rest) = splitProcessor(text) {
            processorName = processor
            text = rest
        } else if let star = text.firstIndex(of: "*"), star != text.startIndex {
            // `UBER *TRIP`, `DOORDASH*DASHPASS`: the merchant comes before the star.
            text = String(text[..<star])
        }

        var words = text.split(separator: " ").map(String.init)
        words = words.map(removingWebAddress).filter { $0.contains { $0.isLetter || $0.isNumber } }
        // A store number or reference code ends the name, and whatever
        // follows it is a location: `LOBLAWS #1032 TORONTO ON`.
        if let code = words.dropFirst().firstIndex(where: isCode) { words = Array(words[..<code]) }
        if words.count == 1, !words[0].contains(where: \.isLetter) { words = [] }
        while words.count > 1, let last = words.last, isTrailingNoise(last) { words.removeLast() }
        if words.count > 1, let city = trailingCityLength(words) { words.removeLast(city) }

        let name = words.map(titleCased).joined(separator: " ")
        if !name.isEmpty { return name }
        if let processorName { return processorName }
        return text.isEmpty ? rawDescription : text
    }

    // MARK: - Steps

    /// How Scotiabank chequing Statements start a description.
    private static let bankPrefixes = [
        "point of sale purchase", "pos purchase", "interac purchase", "visa debit purchase",
        "mb-bill payment", "pc-bill payment", "bill payment", "pre-authorized debit",
        "debit memo", "mb-", "pc-",
    ]

    private static func removingBankPrefix(_ text: String) -> String {
        let lower = text.lowercased()
        for prefix in bankPrefixes where lower.hasPrefix(prefix) {
            let rest = text.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces)
            if !rest.isEmpty { return rest }
        }
        return text
    }

    /// Descriptions whose name can't be read off the text.
    private static let knownMerchants: [(prefix: String, name: String)] = [
        ("AMZN MKTP CA", "Amazon.ca"), ("AMAZON.CA", "Amazon.ca"), ("AMZN MKTP US", "Amazon.com"),
        ("AMZN MKTP", "Amazon"), ("AMAZON.COM", "Amazon.com"), ("AMZN", "Amazon"),
        ("UBER *EATS", "Uber Eats"), ("UBER* EATS", "Uber Eats"), ("UBER EATS", "Uber Eats"), ("UBEREATS", "Uber Eats"),
        ("DOORDASH", "DoorDash"), ("SKIPTHEDISHES", "SkipTheDishes"),
        ("APPLE.COM/BILL", "Apple"),
    ]

    private static func knownMerchant(_ text: String) -> String? {
        let upper = text.uppercased()
        return knownMerchants.first { upper.hasPrefix($0.prefix) }?.name
    }

    /// Payment processors that put their own name first: `SQ *THE WREN BISTRO`.
    private static let processors: [(prefix: String, name: String)] = [
        ("SQ", "Square"), ("TST", "Toast"), ("SP", "Shopify"), ("PAYPAL", "PayPal"), ("PP", "PayPal"), ("IZ", "Zettle"),
    ]

    private static func splitProcessor(_ text: String) -> (processor: String, rest: String)? {
        guard let star = text.firstIndex(of: "*") else { return nil }
        let before = text[..<star].trimmingCharacters(in: .whitespaces).uppercased()
        guard let processor = processors.first(where: { $0.prefix == before }) else { return nil }
        let rest = text[text.index(after: star)...].trimmingCharacters(in: .whitespaces)
        return (processor.name, rest)
    }

    /// `NETFLIX.COM` → `NETFLIX`; `HELP.UBER.COM` → empty.
    private static func removingWebAddress(_ word: String) -> String {
        let lower = word.lowercased()
        for suffix in [".com", ".ca", ".net"] {
            if let range = lower.range(of: suffix), lower[range.upperBound...].allSatisfy({ $0 != "." }) {
                let host = word[..<word.index(word.startIndex, offsetBy: lower.distance(from: lower.startIndex, to: range.lowerBound))]
                return host.contains(".") ? "" : String(host)
            }
        }
        return word
    }

    /// A store number, reference or masked account: anything with a digit,
    /// a `#` or a `*`.
    private static func isCode(_ word: String) -> Bool {
        word.contains { $0.isNumber || $0 == "#" || $0 == "*" }
    }

    private static let provinces: Set<String> = ["ON", "QC", "BC", "AB", "MB", "SK", "NS", "NB", "NL", "PE", "PEI", "YT", "NT", "NU", "CA", "CAN"]
    /// Pre-authorized payment markers.
    private static let paymentMarkers: Set<String> = ["PAP", "PAD", "PREAUTH", "PENDING"]

    private static func isTrailingNoise(_ word: String) -> Bool {
        let upper = word.uppercased()
        return provinces.contains(upper) || paymentMarkers.contains(upper)
    }

    private static let cities: [[String]] = [
        "TORONTO", "NORTH YORK", "SCARBOROUGH", "ETOBICOKE", "MISSISSAUGA", "BRAMPTON", "MARKHAM", "VAUGHAN",
        "RICHMOND HILL", "OAKVILLE", "BURLINGTON", "HAMILTON", "OTTAWA", "KINGSTON", "LONDON", "WATERLOO",
        "KITCHENER", "GUELPH", "WINDSOR", "BARRIE", "MONTREAL", "MONTRÉAL", "LAVAL", "QUEBEC", "GATINEAU",
        "VANCOUVER", "BURNABY", "SURREY", "RICHMOND", "VICTORIA", "KELOWNA", "CALGARY", "EDMONTON",
        "WINNIPEG", "REGINA", "SASKATOON", "HALIFAX", "MONCTON", "FREDERICTON", "ST. JOHN'S", "CHARLOTTETOWN",
    ].map { $0.split(separator: " ").map(String.init) }

    private static func trailingCityLength(_ words: [String]) -> Int? {
        let upper = words.map { $0.uppercased() }
        return cities
            .filter { $0.count < upper.count && Array(upper.suffix($0.count)) == $0 }
            .map(\.count).max()
    }

    /// Kept in capitals rather than title-cased.
    private static let acronyms: Set<String> = [
        "IKEA", "KFC", "IGA", "LCBO", "SAQ", "TTC", "STM", "BMO", "CIBC", "RBC", "TD", "HMV", "CN", "CP",
        "BC", "ETR", "GO", "OC", "A&W", "H&M", "T&T", "UPS",
    ]

    /// `PETRO-CANADA` → `Petro-Canada`, `SAM'S` → `Sam's`.
    private static func titleCased(_ word: String) -> String {
        if acronyms.contains(word.uppercased()) { return word.uppercased() }
        var result = ""
        var startOfWord = true
        for character in word.lowercased() {
            result.append(startOfWord ? Character(character.uppercased()) : character)
            startOfWord = "-/&.".contains(character)
        }
        return result
    }
}
