import Foundation
import GRDB

/// The LoonieTracker Core: the one facade the whole UI talks to.
///
/// Each feature adds its commands and queries in its own extension file
/// (`LoonieTracker+Import.swift`, `LoonieTracker+Transactions.swift`, …) and
/// its tables in its own migration under `Database/Migrations/`. The database
/// itself never leaves the Core.
public final class LoonieTracker: Sendable {
    let database: any DatabaseWriter

    private init(database: any DatabaseWriter) throws {
        self.database = database
        try Migrations.migrator.migrate(database)
    }

    /// Opens (creating if needed) the database file at `url`.
    public convenience init(databaseAt url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try self.init(database: DatabasePool(path: url.path, configuration: Self.configuration))
    }

    /// A tracker over a fresh in-memory database, for tests and previews.
    public static func inMemory() throws -> LoonieTracker {
        try LoonieTracker(database: DatabaseQueue(configuration: configuration))
    }

    /// `~/Library/Application Support/LoonieTracker/LoonieTracker.sqlite`.
    public static func defaultDatabaseURL() throws -> URL {
        try FileManager.default
            .url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("LoonieTracker", isDirectory: true)
            .appendingPathComponent("LoonieTracker.sqlite")
    }

    private static var configuration: Configuration {
        var configuration = Configuration()
        configuration.foreignKeysEnabled = true
        return configuration
    }
}
