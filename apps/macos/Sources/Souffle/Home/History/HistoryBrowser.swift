import Foundation
import Observation
import SouffleCore

/// État de l'onglet Historique : la recherche et la ligne survolée (pas de @State sans Xcode).
@MainActor
@Observable
final class HistoryBrowser {
    var query = ""
    var hovered: UUID?
    /// Dictée ouverte depuis la recherche : l'onglet défile jusqu'à elle et la surligne un instant.
    var revealed: UUID?

    func reveal(_ id: UUID) {
        query = ""
        revealed = id
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2.5))
            if self?.revealed == id { self?.revealed = nil }
        }
    }

    func days(from records: [DictationRecord]) -> [HistoryDays.Day] {
        HistoryDays.group(records, calendar: .current, matching: query)
    }
}
