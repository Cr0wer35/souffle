import Foundation
import Observation
import SouffleCore

/// État de l'onglet Historique : la recherche et la ligne survolée (pas de @State sans Xcode).
@MainActor
@Observable
final class HistoryBrowser {
    var query = ""
    var hovered: UUID?

    func days(from records: [DictationRecord]) -> [HistoryDays.Day] {
        HistoryDays.group(records, calendar: .current, matching: query)
    }
}
