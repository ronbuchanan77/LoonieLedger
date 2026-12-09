import GRDB

extension Migration {
    /// What a Rule was before an edit saved as "future Statements only", so
    /// the Statements already imported stay sorted the old way
    /// (`RuleVersionsJSON`).
    static let v10RuleEarlierVersions = Migration(identifier: "v10_rule_earlier_versions") { db in
        try db.execute(sql: "ALTER TABLE rules ADD COLUMN earlier_versions_json TEXT NOT NULL DEFAULT '[]'")
    }
}
