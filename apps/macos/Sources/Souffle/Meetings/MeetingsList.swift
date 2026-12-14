import Foundation
import Observation
import SouffleCore

/// La recherche et les filtres de la liste des réunions. Les mots se cherchent dans l'index du stockage, jamais en relisant
/// les transcriptions sur le fil principal.
@MainActor
@Observable
final class MeetingsList {
    enum Filter: Hashable {
        case all
        case withActions
        case platform(CallPlatform)
    }

    /// Les réunions d'un jour, la plus récente d'abord.
    struct Day: Identifiable {
        let day: DayKey
        let meetings: [MeetingRecord]
        var id: DayKey { day }
    }

    private static let typingPause: Duration = .milliseconds(120)

    var query = "" {
        didSet { if query != oldValue { search(after: Self.typingPause) } }
    }
    var filter: Filter = .all
    var hovered: UUID?
    /// Les réunions qui contiennent `query` ; nil : pas de recherche. Pendant la suivante, celles d'avant restent.
    private var found: Set<UUID>?
    @ObservationIgnored private var searching: Task<Void, Never>?
    @ObservationIgnored private let find: (String) async throws -> Set<UUID>

    init(find: @escaping (String) async throws -> Set<UUID>) {
        self.find = find
    }

    /// Les réunions ont changé : une recherche ouverte les relit.
    func recordsChanged() {
        if found != nil || searching != nil { search(after: .zero) }
    }

    private func search(after pause: Duration) {
        searching?.cancel()
        let query = query
        guard !MeetingSearch.normalized(query).isEmpty else {
            (searching, found) = (nil, nil)
            return
        }
        searching = Task {
            do {
                try await Task.sleep(for: pause)
                let ids = try await find(query)
                guard !Task.isCancelled else { return }
                found = ids
            } catch is CancellationError {
            } catch {
                Log.meetings.error("Meetings search failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// Les services présents, pour les filtres : on ne propose pas un filtre qui ne trouverait rien.
    func platforms(in records: [MeetingRecord]) -> [CallPlatform] {
        let present = Set(records.compactMap(\.platform))
        return CallPlatform.allCases.filter(present.contains)
    }

    /// Réunions retenues par la recherche (titre, transcription, notes ; sans casse ni accents) et le filtre.
    func days(of records: [MeetingRecord]) -> [Day] {
        let kept = records.filter { matches($0) && (found?.contains($0.id) ?? true) }
        let calendar = Calendar.current
        let byDay = Dictionary(grouping: kept) { DayKey($0.startedAt, calendar: calendar) }
        return byDay.keys.sorted(by: >).map { Day(day: $0, meetings: byDay[$0, default: []].sorted { $0.startedAt > $1.startedAt }) }
    }

    private func matches(_ record: MeetingRecord) -> Bool {
        switch filter {
        case .all: true
        case .withActions: !(record.notes?.actions.isEmpty ?? true)
        case .platform(let platform): record.platform == platform
        }
    }
}
