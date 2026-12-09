import GRDB

extension Migration {
    /// Adds the Starter Rules, once: a migration runs only the first time a
    /// database is opened, so this is "on first launch". After that they are
    /// ordinary Rules; no later migration may change Rule rows.
    static let v4StarterRules = Migration(identifier: "v4_starter_rules") { db in
        for (priority, starter) in StarterRules.all.enumerated() {
            let draft = starter.draft
            try db.execute(
                sql: """
                    INSERT INTO rules (id, name, priority, is_enabled, stop_processing, match_mode, conditions_json,
                        target_category_id, override_merchant_name, add_tags_json, exclusion_reason,
                        is_starter, starter_key)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 1, ?)
                    """,
                arguments: [
                    "starter-\(starter.key)", draft.name, priority, draft.isEnabled, draft.stopsProcessing,
                    draft.match.rawValue, RuleConditionsJSON.encode(draft.conditions),
                    draft.actions.categoryID, draft.actions.renameMerchantTo,
                    RuleConditionsJSON.encodeTags(draft.actions.addTags), draft.actions.exclude?.rawValue,
                    starter.key,
                ]
            )
        }
    }
}
