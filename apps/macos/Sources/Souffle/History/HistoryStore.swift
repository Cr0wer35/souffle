import Foundation
import Observation
import SouffleCore
import SouffleStorage

/// Historique local des dictées : date, app, mots, délai ; le texte collé seulement si l'utilisateur l'active.
/// Toutes les dictées, dans `souffle.db` (~/Library/Application Support/Souffle/), jusqu'à ce que l'utilisateur les
/// efface. L'ancien `history.json` y est importé une fois au lancement.
@MainActor
@Observable
final class HistoryStore {
    private static let enabledKey = "historyEnabled"
    private static let keepsTextKey = "historyKeepsText"

    private(set) var records: [DictationRecord] = []

    var isEnabled: Bool {
        didSet {
            defaults.set(isEnabled, forKey: Self.enabledKey)
            if !isEnabled { clear() }
        }
    }

    /// Garder le texte collé, pour le retrouver et le recopier depuis l'Accueil. Activé par défaut (Mathis,
    /// 2026-12-11) ; le désactiver efface les textes déjà gardés.
    var keepsText: Bool {
        didSet {
            defaults.set(keepsText, forKey: Self.keepsTextKey)
            if !keepsText { eraseTexts() }
        }
    }

    @ObservationIgnored private let directory: URL
    @ObservationIgnored private let defaults: UserDefaults
    /// `nil` si le fichier n'a pas pu s'ouvrir : l'historique vit alors en mémoire jusqu'à la fermeture.
    @ObservationIgnored private let database: SQLiteDictationStore?
    /// Dernière écriture lancée : chacune attend la précédente, pour qu'un effacement passe après l'ajout qui le précède.
    @ObservationIgnored private var lastWrite: Task<Void, Never>?

    init(directory: URL = HistoryStore.defaultDirectory, defaults: UserDefaults = .standard) {
        self.directory = directory
        self.defaults = defaults
        isEnabled = defaults.object(forKey: Self.enabledKey) as? Bool ?? true
        keepsText = defaults.object(forKey: Self.keepsTextKey) as? Bool ?? true
        // Lecture synchrone, comme l'ancien fichier : la progression part de ces dictées dès le lancement.
        do {
            let opening = try SQLiteDictationStore.open(fileURL: directory.appendingPathComponent("souffle.db"),
                                                        legacyDirectory: directory)
            database = opening.store
            records = opening.records
            Self.log(opening.legacyImport)
        } catch {
            database = nil
            Log.history.error("History unreadable, starting empty: \(error.localizedDescription, privacy: .public)")
        }
        // Textes restés sur disque alors que l'option est coupée (effacement échoué, ou ancien fichier) : on les retire.
        if !keepsText { eraseTexts() }
    }

    /// Appelé après la coche : la mémoire tout de suite, le disque hors du fil principal.
    func append(_ record: DictationRecord) {
        guard isEnabled else { return }
        let kept = keepsText ? record : record.withoutText()
        records.append(kept)
        write("History not saved") { try await $0.insert(kept) }
    }

    func clear() {
        records.removeAll()
        let directory = directory
        write("History not cleared") { database in
            try await database.deleteAll()
            try LegacyHistory.removeFiles(in: directory)
            Log.history.info("History cleared")
        }
    }

    private func eraseTexts() {
        guard records.contains(where: { $0.text != nil }) else { return }
        records = records.map { $0.withoutText() }
        let directory = directory
        write("History texts not erased") { database in
            try await database.eraseTexts()
            try LegacyHistory.removeFiles(in: directory)
            Log.history.info("History texts erased")
        }
    }

    // MARK: - Fichier

    static var defaultDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Souffle", isDirectory: true)
    }

    /// Les écritures passent une à une, dans l'ordre où elles ont été demandées, sur l'acteur du fichier.
    private func write(_ failure: String, _ operation: @escaping @Sendable (SQLiteDictationStore) async throws -> Void) {
        guard let database else { return }
        let previous = lastWrite
        lastWrite = Task {
            await previous?.value
            do {
                try await operation(database)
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
        case .unreadable:
            Log.history.error("Old history unreadable, kept aside as history.unreadable.json")
        }
    }
}
