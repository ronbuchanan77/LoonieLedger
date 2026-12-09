import GRDB

extension Migration {
    /// Every transaction each Statement printed, by fingerprint, including
    /// the ones an earlier overlapping Statement already brought in. Removing
    /// a Statement then keeps the transactions another Statement also printed.
    ///
    /// Statements imported before this migration are filled in from the
    /// transactions they brought in; what they printed but skipped as already
    /// stored wasn't kept, so it can't be filled in.
    static let v11StatementFingerprints = Migration(identifier: "v11_statement_fingerprints") { db in
        try db.execute(sql: """
            CREATE TABLE statement_fingerprints (
                statement_id TEXT NOT NULL REFERENCES statements(id) ON DELETE CASCADE,
                fingerprint TEXT NOT NULL,
                statement_position INTEGER NOT NULL,
                PRIMARY KEY (statement_id, fingerprint)
            );
            CREATE INDEX statement_fingerprints_by_fingerprint ON statement_fingerprints (fingerprint);
            INSERT INTO statement_fingerprints (statement_id, fingerprint, statement_position)
                SELECT statement_id, import_fingerprint, statement_position
                FROM transactions WHERE import_fingerprint IS NOT NULL;
            """)
    }
}
