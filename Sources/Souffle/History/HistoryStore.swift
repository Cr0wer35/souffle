import Foundation
import Observation
import SouffleCore

/// Historique local des dictées : métadonnées uniquement (date, app, mots, délai), jamais le texte.
/// Fichier JSON dans ~/Library/Application Support/Souffle/, les 500 dernières dictées.
@MainActor
@Observable
final class HistoryStore {
    private static let limit = 500
    private static let enabledKey = "historyEnabled"

    private(set) var records: [DictationRecord] = []

    var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: Self.enabledKey)
            if !isEnabled { clear() }
        }
    }

    @ObservationIgnored private let fileURL: URL

    init(directory: URL = HistoryStore.defaultDirectory) {
        fileURL = directory.appendingPathComponent("history.json")
        isEnabled = UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true
        records = load()
    }

    func append(_ record: DictationRecord) {
        guard isEnabled else { return }
        records.append(record)
        if records.count > Self.limit { records.removeFirst(records.count - Self.limit) }
        save()
    }

    func clear() {
        records.removeAll()
        try? FileManager.default.removeItem(at: fileURL)
        Log.history.info("History cleared")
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
