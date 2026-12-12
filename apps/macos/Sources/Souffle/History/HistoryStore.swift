import Foundation
import Observation
import SouffleCore

/// Historique local des dictées : date, app, mots, délai ; le texte collé seulement si l'utilisateur l'active.
/// Fichier JSON dans ~/Library/Application Support/Souffle/, les 500 dernières dictées.
@MainActor
@Observable
final class HistoryStore {
    private static let limit = 500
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

    @ObservationIgnored private let fileURL: URL
    @ObservationIgnored private let defaults: UserDefaults

    init(directory: URL = HistoryStore.defaultDirectory, defaults: UserDefaults = .standard) {
        fileURL = directory.appendingPathComponent("history.json")
        self.defaults = defaults
        isEnabled = defaults.object(forKey: Self.enabledKey) as? Bool ?? true
        keepsText = defaults.object(forKey: Self.keepsTextKey) as? Bool ?? true
        records = load()
        // Textes restés sur disque alors que l'option est coupée (écriture d'effacement échouée) : on les retire.
        if !keepsText { eraseTexts() }
    }

    func append(_ record: DictationRecord) {
        guard isEnabled else { return }
        records.append(keepsText ? record : record.withoutText())
        if records.count > Self.limit { records.removeFirst(records.count - Self.limit) }
        save()
    }

    func clear() {
        records.removeAll()
        try? FileManager.default.removeItem(at: fileURL)
        Log.history.info("History cleared")
    }

    private func eraseTexts() {
        guard records.contains(where: { $0.text != nil }) else { return }
        records = records.map { $0.withoutText() }
        save()
        Log.history.info("History texts erased")
    }

    // MARK: - Fichier

    static var defaultDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Souffle", isDirectory: true)
    }

    private func load() -> [DictationRecord] {
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        do {
            return try JSONDecoder().decode([DictationRecord].self, from: data)
        } catch {
            Log.history.error("History unreadable, starting empty: \(error.localizedDescription, privacy: .public)")
            return []
        }
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(records).write(to: fileURL, options: .atomic)
        } catch {
            Log.history.error("History not saved: \(error.localizedDescription, privacy: .public)")
        }
    }
}
