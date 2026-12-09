import Foundation

/// The stored form of a Rule's earlier versions (`rules.earlier_versions_json`):
/// a JSON array, oldest first. Conditions use `RuleConditionsJSON`'s format.
/// This format is part of the database, so only ever add to it.
///
/// ```json
/// [{"match":"all","conditions":[…],"category_id":"dining","add_tags":["greek"],
///   "rename":null,"exclude":null,"stop":false,"from":null,"until":4}]
/// ```
enum RuleVersionsJSON {
    static func encode(_ versions: [RuleVersion]) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        // Encoding plain strings, numbers and booleans can't fail.
        return String(decoding: try! encoder.encode(versions.map(Stored.init)), as: UTF8.self)
    }

    static func decode(_ json: String) throws -> [RuleVersion] {
        try JSONDecoder().decode([Stored].self, from: Data(json.utf8)).map { try $0.version() }
    }

    private struct Stored: Codable {
        var match: String
        var conditions: String
        var category_id: String?
        var add_tags: [String]
        var rename: String?
        var exclude: String?
        var stop: Bool
        var from: Int?
        var until: Int

        init(_ version: RuleVersion) {
            match = version.match.rawValue
            conditions = RuleConditionsJSON.encode(version.conditions)
            category_id = version.actions.categoryID
            add_tags = version.actions.addTags
            rename = version.actions.renameMerchantTo
            exclude = version.actions.exclude?.rawValue
            stop = version.stopsProcessing
            from = version.appliesFromStatementImport
            until = version.appliesUntilStatementImport
        }

        func version() throws -> RuleVersion {
            RuleVersion(
                match: RuleMatch(rawValue: match) ?? .all,
                conditions: try RuleConditionsJSON.decode(conditions),
                actions: RuleActions(categoryID: category_id, addTags: add_tags, renameMerchantTo: rename,
                                     exclude: exclude.flatMap(ExclusionReason.init(rawValue:))),
                stopsProcessing: stop,
                appliesFromStatementImport: from,
                appliesUntilStatementImport: until
            )
        }
    }
}
