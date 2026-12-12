/// Le format sur disque des réunions, pensé pour d'autres lecteurs (un serveur, une app Windows) : instants en
/// millisecondes entières, énumérations en chaînes courtes, `updated_at_ms` sur chaque ligne, suppressions notées
/// sans contenu dans `deleted_meetings` pour une future synchronisation.
/// Chaque version du format est une migration ; `PRAGMA user_version` dit la dernière appliquée.
enum Schema {
    /// Migration `n` (index `n - 1`) : amène le fichier à la version `n`. On ajoute, on ne réécrit jamais.
    static let migrations = [version1]

    /// Réglages de la connexion, puis migrations manquantes. À chaque ouverture.
    static func prepare(_ connection: SQLiteConnection) throws {
        // Le mode WAL est gardé par le fichier mais ne peut pas changer dans une transaction : avant les migrations.
        try connection.execute("PRAGMA journal_mode = WAL")
        // Propre à la connexion, donc à chaque ouverture : ce qui est effacé est recouvert de zéros.
        try connection.execute("PRAGMA secure_delete = ON")
        try migrate(connection)
    }

    static func migrate(_ connection: SQLiteConnection) throws {
        let current = try connection.rows("PRAGMA user_version") { $0.int(0) }.first ?? 0
        guard current <= migrations.count else { throw SQLiteError.newerSchema(version: current) }
        for (index, sql) in migrations.enumerated().dropFirst(current) {
            try connection.transaction {
                try connection.execute(sql)
                try connection.execute("PRAGMA user_version = \(index + 1)")
            }
        }
    }

    private static let fullText = "tokenize = 'unicode61 remove_diacritics 2'"

    private static let version1 = """
        CREATE TABLE meetings (
            id TEXT PRIMARY KEY NOT NULL,
            started_at_ms INTEGER NOT NULL,
            ended_at_ms INTEGER,
            platform TEXT,
            title TEXT NOT NULL,
            status TEXT NOT NULL,
            notes_json TEXT,
            notes_version INTEGER,
            updated_at_ms INTEGER NOT NULL
        );
        CREATE INDEX meetings_started_at ON meetings (started_at_ms);

        CREATE TABLE segments (
            meeting_id TEXT NOT NULL,
            source TEXT NOT NULL,
            speaker_index INTEGER,
            start_ms INTEGER NOT NULL,
            end_ms INTEGER NOT NULL,
            text TEXT NOT NULL,
            updated_at_ms INTEGER NOT NULL
        );
        CREATE INDEX segments_meeting ON segments (meeting_id);

        CREATE TABLE gaps (
            meeting_id TEXT NOT NULL,
            source TEXT NOT NULL,
            start_ms INTEGER NOT NULL,
            end_ms INTEGER NOT NULL
        );
        CREATE INDEX gaps_meeting ON gaps (meeting_id);

        CREATE TABLE deleted_meetings (
            id TEXT PRIMARY KEY NOT NULL,
            deleted_at_ms INTEGER NOT NULL
        );

        -- Index de recherche : une ligne par segment ; une ligne par texte de la réunion hors transcription
        -- (titre, titre et texte des notes). `secure-delete` retire aussi les mots de l'index à la suppression.
        CREATE VIRTUAL TABLE segments_fts USING fts5 (meeting_id UNINDEXED, text, \(fullText));
        INSERT INTO segments_fts (segments_fts, rank) VALUES ('secure-delete', 1);
        CREATE VIRTUAL TABLE notes_fts USING fts5 (meeting_id UNINDEXED, text, \(fullText));
        INSERT INTO notes_fts (notes_fts, rank) VALUES ('secure-delete', 1);
        """
}
