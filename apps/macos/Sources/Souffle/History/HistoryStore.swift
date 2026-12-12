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

    /// Dictées gardées avec leur texte.
    var textCount: Int { records.filter { $0.text != nil }.count }

    @ObservationIgnored private let fileURL: URL
    @ObservationIgnored private let defaults: UserDefaults

    init(directory: URL = HistoryStore.defaultDirectory, defaults: UserDefaults = .standard) {
        fileURL = directory.appendingPathComponent("history.json")
        self.defaults = defaults
        isEnabled = defaults.object(forKey: Self.enabledKey) as? Bool ?? true
        keepsText = defaults.object(forKey: Self.keepsTextKey) as? Bool ?? true
        records = load()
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

    func eraseTexts() {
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
            // Jamais écrasé : le fichier illisible est mis de côté, l'historique repart à vide à côté de lui.
            let aside = fileURL.deletingPathExtension()
                .appendingPathExtension("unreadable-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: fileURL, to: aside)
            Log.history.error("History unreadable, moved aside: \(error.localizedDescription, privacy: .public)")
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
