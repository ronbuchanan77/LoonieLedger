import Foundation
import StatementReader

/// The stored form of a Rule's conditions (`rules.conditions_json`): a JSON
/// array of `{"field", "op", "values"}` objects. Amounts are cents written as
/// strings. This format is part of the database, so only ever add to it.
///
/// ```json
/// [{"field":"merchant_name","op":"starts_with","values":["Loblaws","No Frills"]},
///  {"field":"amount","op":"between","values":["1000","5000"]}]
/// ```
enum RuleConditionsJSON {
    struct DecodingFailed: Error, CustomStringConvertible {
        var description: String
    }

    static func encode(_ conditions: [RuleCondition]) -> String {
        let stored = conditions.map(Stored.init)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        // Encoding plain strings can't fail.
        return String(decoding: try! encoder.encode(stored), as: UTF8.self)
    }

    static func decode(_ json: String) throws -> [RuleCondition] {
        try JSONDecoder().decode([Stored].self, from: Data(json.utf8)).map { try $0.condition() }
    }

    static func encodeTags(_ tags: [String]) -> String {
        String(decoding: try! JSONEncoder().encode(tags), as: UTF8.self)
    }

    static func decodeTags(_ json: String?) -> [String] {
        guard let json else { return [] }
        return (try? JSONDecoder().decode([String].self, from: Data(json.utf8))) ?? []
    }

    private struct Stored: Codable {
        var field: String
        var op: String
        var values: [String]

        init(_ condition: RuleCondition) {
            switch condition {
            case .merchantName(let match): (field, op, values) = ("merchant_name", Self.op(match), Self.values(match))
            case .rawDescription(let match): (field, op, values) = ("raw_description", Self.op(match), Self.values(match))
            case .amount(let match):
                field = "amount"
                switch match {
                case .exactly(let cents): (op, values) = ("equals", [String(cents)])
                case .over(let cents): (op, values) = ("greater_than", [String(cents)])
                case .under(let cents): (op, values) = ("less_than", [String(cents)])
                case .between(let low, let high): (op, values) = ("between", [String(low), String(high)])
                }
            case .account(let ids): (field, op, values) = ("account", "is_any_of", ids)
            case .dayOfWeek(let match): (field, op, values) = ("day_of_week", "is", [match.rawValue])
            case .kind(let kinds): (field, op, values) = ("kind", "is_any_of", kinds.map(\.rawValue))
            }
        }

        func condition() throws -> RuleCondition {
            switch field {
            case "merchant_name": return .merchantName(try textMatch())
            case "raw_description": return .rawDescription(try textMatch())
            case "amount":
                let cents = values.compactMap(Int.init)
                switch (op, cents.count) {
                case ("equals", 1): return .amount(.exactly(cents[0]))
                case ("greater_than", 1): return .amount(.over(cents[0]))
                case ("less_than", 1): return .amount(.under(cents[0]))
                case ("between", 2): return .amount(.between(cents[0], cents[1]))
                default: break
                }
            case "account": return .account(isAnyOf: values)
            case "day_of_week":
                if let match = values.first.flatMap(DayOfWeekMatch.init(rawValue:)) { return .dayOfWeek(match) }
            case "kind": return .kind(isAnyOf: values.compactMap(TransactionKind.init(rawValue:)))
            default: break
            }
            throw DecodingFailed(description: "Unknown Rule condition \(field) \(op) \(values)")
        }

        private func textMatch() throws -> TextMatch {
            switch op {
            case "is_any_of": return .isAnyOf(values)
            case "contains": return .contains(values)
            case "starts_with": return .startsWith(values)
            case "regex": return .matchesPattern(values.first ?? "")
            default: throw DecodingFailed(description: "Unknown text comparison \(op)")
            }
        }

        private static func op(_ match: TextMatch) -> String {
            switch match {
            case .isAnyOf: "is_any_of"
            case .contains: "contains"
            case .startsWith: "starts_with"
            case .matchesPattern: "regex"
            }
        }

        private static func values(_ match: TextMatch) -> [String] {
            switch match {
            case .isAnyOf(let values), .contains(let values), .startsWith(let values): values
            case .matchesPattern(let pattern): [pattern]
            }
        }
    }
}
