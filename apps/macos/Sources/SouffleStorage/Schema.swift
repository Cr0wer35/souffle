/// Le format sur disque de `souffle.db` (réunions et dictées), pensé pour d'autres lecteurs (un serveur, une app
/// Windows) : identifiants UUID faits sur le Mac, instants en millisecondes entières UTC, énumérations en chaînes
/// courtes, `updated_at_ms` sur chaque ligne, suppressions notées sans contenu (`deleted_meetings`,
/// `deleted_dictations`) pour une future synchronisation. Les index plein texte sont dérivés des tables : jamais
/// synchronisés, reconstruits au besoin.
/// Chaque version du format est une migration ; `PRAGMA user_version` dit la dernière appliquée.
enum Schema {
    /// Migration `n` (index `n - 1`) : amène le fichier à la version `n`. On ajoute, on ne réécrit jamais.
    static let migrations = [version1, version2, version3, version4, version5, version6, version7]

    /// Réglages de la connexion, puis migrations manquantes. À chaque ouverture.
    static func prepare(_ connection: SQLiteConnection) throws {
        // Plusieurs acteurs ouvrent le même fichier, chacun sa connexion : on attend l'autre au lieu d'échouer. En
        // premier : passer en WAL prend déjà un verrou.
        try connection.execute("PRAGMA busy_timeout = 5000")
        // Le mode WAL est gardé par le fichier mais ne peut pas changer dans une transaction : avant les migrations.
        try connection.execute("PRAGMA journal_mode = WAL")
        // Propre à la connexion, donc à chaque ouverture : ce qui est effacé est recouvert de zéros.
        try connection.execute("PRAGMA secure_delete = ON")
        try migrate(connection)
    }

    /// Les migrations manquantes, d'un bloc. La version est relue sous le verrou d'écriture : deux ouvertures
    /// simultanées d'un fichier neuf ne migrent qu'une fois, la seconde trouve le fichier à jour.
    static func migrate(_ connection: SQLiteConnection) throws {
        guard try version(connection) != migrations.count else { return }
        try connection.transaction {
            let current = try version(connection)
            guard current <= migrations.count else { throw SQLiteError.newerSchema(version: current) }
            for (index, sql) in migrations.enumerated().dropFirst(current) {
                try connection.execute(sql)
                try connection.execute("PRAGMA user_version = \(index + 1)")
            }
        }
    }

    private static func version(_ connection: SQLiteConnection) throws -> Int {
        try connection.rows("PRAGMA user_version") { $0.int(0) }.first ?? 0
    }

    private static let fullText = "tokenize = 'unicode61 remove_diacritics 2'"

    /// Notes d'une réunion lisibles par `json_each`, `'{}'` sinon : des notes mal formées n'arrêtent pas la migration,
    /// elles ne sont simplement pas indexées (comme pour la liste, qui ne les lit pas).
    private static let validNotes = "CASE WHEN json_valid(meetings.notes_json) THEN meetings.notes_json ELSE '{}' END"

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

    /// Dictées, et index des réunions refaits avec de quoi ouvrir un résultat à sa place : le début du passage
    /// (`start_ms`) et la nature du texte des notes (`kind`). Ces index sont dérivés : on les reconstruit depuis les
    /// tables (`secure_delete` recouvre les pages de l'ancien index).
    private static let version2 = """
        CREATE TABLE dictations (
            id TEXT PRIMARY KEY NOT NULL,
            created_at_ms INTEGER NOT NULL,
            app_name TEXT,
            words INTEGER NOT NULL,
            latency_ms INTEGER,
            speaking_ms INTEGER,
            text TEXT,
            updated_at_ms INTEGER NOT NULL
        );
        CREATE INDEX dictations_created_at ON dictations (created_at_ms);

        CREATE TABLE deleted_dictations (
            id TEXT PRIMARY KEY NOT NULL,
            deleted_at_ms INTEGER NOT NULL
        );

        -- Une ligne par dictée qui garde son texte.
        CREATE VIRTUAL TABLE dictations_fts USING fts5 (dictation_id UNINDEXED, text, \(fullText));
        INSERT INTO dictations_fts (dictations_fts, rank) VALUES ('secure-delete', 1);

        DROP TABLE segments_fts;
        CREATE VIRTUAL TABLE segments_fts USING fts5 (meeting_id UNINDEXED, start_ms UNINDEXED, text, \(fullText));
        INSERT INTO segments_fts (segments_fts, rank) VALUES ('secure-delete', 1);
        INSERT INTO segments_fts (meeting_id, start_ms, text) SELECT meeting_id, start_ms, text FROM segments ORDER BY rowid;

        -- Mêmes textes qu'en v1, dans le même ordre, chacun avec sa nature (`MeetingTextKind`).
        DROP TABLE notes_fts;
        CREATE VIRTUAL TABLE notes_fts USING fts5 (meeting_id UNINDEXED, kind UNINDEXED, text, \(fullText));
        INSERT INTO notes_fts (notes_fts, rank) VALUES ('secure-delete', 1);
        INSERT INTO notes_fts (meeting_id, kind, text) SELECT id, 'title', title FROM meetings;
        INSERT INTO notes_fts (meeting_id, kind, text)
            SELECT id, 'notes_title', json_extract(notes_json, '$.title') FROM meetings WHERE json_valid(notes_json);
        INSERT INTO notes_fts (meeting_id, kind, text)
            SELECT id, 'summary', json_extract(notes_json, '$.summary') FROM meetings WHERE json_valid(notes_json);
        INSERT INTO notes_fts (meeting_id, kind, text)
            SELECT meetings.id, 'decision', decision.value FROM meetings, json_each(\(validNotes), '$.decisions') AS decision;
        INSERT INTO notes_fts (meeting_id, kind, text)
            SELECT meetings.id, 'action', json_extract(action.value, '$.text')
            FROM meetings, json_each(\(validNotes), '$.actions') AS action;
        """
    /// Pourquoi la transcription manque sur un intervalle : connexion perdue (tout ce qui existait avant) ou pause
    /// demandée, une ligne par source.
    private static let version3 = """
        ALTER TABLE gaps ADD COLUMN kind TEXT NOT NULL DEFAULT 'connection';
        """

    /// Noms donnés aux voix d'une réunion (« Voix 2 » devient « Claire »), pour toute la réunion. Une voix se désigne
    /// comme dans `segments` : `source` et `speaker_index`. `notes_failure` : pourquoi la dernière demande de notes a
    /// échoué, libellé court sans contenu de la réunion.
    private static let version4 = """
        CREATE TABLE speaker_names (
            meeting_id TEXT NOT NULL,
            source TEXT NOT NULL,
            speaker_index INTEGER NOT NULL,
            name TEXT NOT NULL,
            updated_at_ms INTEGER NOT NULL,
            PRIMARY KEY (meeting_id, source, speaker_index)
        );
        ALTER TABLE meetings ADD COLUMN notes_failure TEXT;
        """

    /// Ce que l'utilisateur note lui-même pendant l'appel, en un seul texte ; vide s'il n'a rien noté.
    private static let version5 = """
        ALTER TABLE meetings ADD COLUMN user_notes TEXT NOT NULL DEFAULT '';
        """

    /// Les questions posées sur une réunion et leurs réponses. `is_cut` : la réponse s'est arrêtée avant sa fin.
    /// `meeting_reports` : chaque compte rendu écrit, un par style et consignes ; celui qu'on montre y est aussi, en plus de
    /// `meetings.notes_json`.
    private static let version6 = """
        CREATE TABLE meeting_questions (
            id TEXT PRIMARY KEY NOT NULL,
            meeting_id TEXT NOT NULL,
            asked_at_ms INTEGER NOT NULL,
            question TEXT NOT NULL,
            answer TEXT NOT NULL,
            is_cut INTEGER NOT NULL DEFAULT 0,
            updated_at_ms INTEGER NOT NULL
        );
        CREATE INDEX meeting_questions_meeting ON meeting_questions (meeting_id);
        CREATE TABLE meeting_reports (
            meeting_id TEXT NOT NULL,
            style TEXT NOT NULL,
            instructions TEXT NOT NULL,
            notes_json TEXT NOT NULL,
            notes_version INTEGER NOT NULL,
            updated_at_ms INTEGER NOT NULL,
            PRIMARY KEY (meeting_id, style, instructions)
        );
        INSERT INTO meeting_reports (meeting_id, style, instructions, notes_json, notes_version, updated_at_ms)
            SELECT id, 'standard', '', notes_json, COALESCE(notes_version, 1), updated_at_ms FROM meetings WHERE notes_json IS NOT NULL;
        """

    /// Ce qui a été entendu, à côté de `text` : jamais indexé, effacé avec lui.
    private static let version7 = """
        ALTER TABLE dictations ADD COLUMN heard TEXT;
        """
}
