import Foundation
import Observation
import SouffleCore
import SouffleStorage

/// Historique local des dictées : date, app, mots, délai ; le texte collé seulement si l'utilisateur l'active.
/// Toutes les dictées, dans `souffle.db` (`SouffleDatabase`), jusqu'à ce que l'utilisateur les efface. L'ancien
/// `history.json` y est importé une fois au lancement ; c'est cette ouverture qui migre le fichier.
@MainActor
@Observable
final class HistoryStore {
    private static let enabledKey = "historyEnabled"
    private static let keepsTextKey = "historyKeepsText"

    private(set) var records: [DictationRecord] = []

    /// Garder les prochaines dictées. Le couper n'efface rien : l'effacement est un geste à part, confirmé
    /// (Mathis, 2026-12-12 : un clic sur l'interrupteur avait tout effacé sans prévenir).
    var isEnabled: Bool {
        didSet { defaults.set(isEnabled, forKey: Self.enabledKey) }
    }

    /// Garder aussi le texte des prochaines dictées. Activé par défaut (Mathis, 2026-12-11). Le couper n'efface pas
    /// les textes déjà gardés : `eraseTexts()` le fait, après confirmation.
    var keepsText: Bool {
        didSet { defaults.set(keepsText, forKey: Self.keepsTextKey) }
    }

    /// Faux si `souffle.db` n'a pas pu s'ouvrir : l'historique de cette session reste en mémoire, et rien de ce qui
    /// est sur le disque ne peut être effacé avant un relancement.
    var isSaved: Bool { database != nil }

    /// Dictées gardées avec leur texte.
    var textCount: Int { records.filter { $0.text != nil }.count }

    @ObservationIgnored private let directory: URL
    @ObservationIgnored private let defaults: UserDefaults
    /// `nil` si le fichier n'a pas pu s'ouvrir : l'historique vit alors en mémoire jusqu'à la fermeture.
    @ObservationIgnored private let database: SQLiteDictationStore?
    /// Dernière écriture lancée : chacune attend la précédente, pour qu'un effacement passe après l'ajout qui le précède.
    @ObservationIgnored private var lastWrite: Task<Void, Never>?

    init(directory: URL = SouffleDatabase.defaultDirectory, defaults: UserDefaults = .standard) {
        self.directory = directory
        self.defaults = defaults
        isEnabled = defaults.object(forKey: Self.enabledKey) as? Bool ?? true
        keepsText = defaults.object(forKey: Self.keepsTextKey) as? Bool ?? true
        // Lecture synchrone, comme l'ancien fichier : la progression part de ces dictées dès le lancement.
        do {
            let opening = try SQLiteDictationStore.open(fileURL: SouffleDatabase.fileURL(in: directory), legacyDirectory: directory)
            database = opening.store
            records = opening.records
            Self.log(opening.legacyImport)
        } catch {
            database = nil
            Log.history.error("History unreadable, starting empty: \(error.localizedDescription, privacy: .public)")
        }
        // Rien n'est effacé ici : couper « garder le texte » peut laisser les textes déjà gardés (Confidentialité,
        // « Arrêter, garder les textes déjà enregistrés »). Seul un effacement confirmé les retire.
    }

    /// Appelé après la coche : la mémoire tout de suite, le disque hors du fil principal.
    func append(_ record: DictationRecord) {
        guard isEnabled else { return }
        let kept = keepsText ? record : record.withoutText()
        records.append(kept)
        guard let database else { return }
        write("History not saved") { try await database.insert(kept) }
    }

    func clear() {
        records.removeAll()
        let (database, directory) = (database, directory)
        write("History not cleared") {
            try await HistoryErase.everything(in: database, legacyDirectory: directory)
            Log.history.info("History cleared")
        }
    }

    /// Toujours jusqu'au disque, même sans texte en mémoire : l'ancien historique mis de côté peut en garder.
    func eraseTexts() {
        records = records.map { $0.withoutText() }
        let (database, directory) = (database, directory)
        write("History texts not erased") {
            try await HistoryErase.texts(in: database, legacyDirectory: directory)
            Log.history.info("History texts erased")
        }
    }

    /// Avant de quitter : la dernière dictée et un effacement confirmé doivent être sur le disque.
    func flush() async {
        await lastWrite?.value
    }

    // MARK: - Fichier

    /// Les écritures passent une à une, dans l'ordre où elles ont été demandées, hors du fil principal pour SQLite.
    private func write(_ failure: String, _ operation: @escaping @Sendable () async throws -> Void) {
        let previous = lastWrite
        lastWrite = Task {
            await previous?.value
            do {
                try await operation()
            } catch {
                Log.history.error("\(failure, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// Des nombres seulement, jamais de texte dicté.
    private static func log(_ legacyImport: LegacyHistory.Import) {
        switch legacyImport {
        case .nothing:
            break
        case .imported(let count):
            Log.history.info("Old history imported: \(count, privacy: .public) dictations")
        case .importedButNotSetAside(let count):
            Log.history.error("Old history imported (\(count, privacy: .public) dictations) but not renamed: read again next launch")
        case .unreadable:
            Log.history.error("Old history unreadable, kept aside as history.unreadable.json")
        case .unreadableButNotSetAside:
            Log.history.error("Old history unreadable and not renamed: left in place, set aside next launch")
        }
    }
}
