import GRDB

/// One named step in the database's history. Each lives in its own file under
/// `Migrations/` as a `static let` on `Migration`.
struct Migration: Sendable {
    let identifier: String
    let migrate: @Sendable (Database) throws -> Void
}

enum Migrations {
    /// Every migration, oldest first. Only ever append: a shipped migration
    /// is never edited, reordered or removed.
    static let all: [Migration] = [
        .v1AccountsStatementsTransactions,
        .v2StatementDeduplication,
        .v3CategoriesRulesTags,
        .v4StarterRules,
        .v6TransactionNotes,
        .v9RefundMatches,
        .v10RuleEarlierVersions,
        .v11StatementFingerprints,
    ]

    static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        for migration in all {
            migrator.registerMigration(migration.identifier, migrate: migration.migrate)
        }
        return migrator
    }
}
