import Foundation
import Observation
import SouffleCore

/// Les réunions gardées sur ce Mac, Notetaker allumé ou non : les compter, toutes les supprimer, appliquer la durée de
/// conservation. Éteindre le Notetaker ne doit pas les garder pour toujours ni empêcher de les effacer.
@MainActor
@Observable
final class StoredMeetings {
    private(set) var count = 0
    /// Ce qu'un raccourcissement de la durée supprimerait, en attente de confirmation (Réglages).
    var pendingRetention: PendingRetention?

    @ObservationIgnored private let openStore: () throws -> any MeetingStore
    @ObservationIgnored private let notetakerOn: () -> Bool
    /// Après une suppression : l'onglet Réunions, s'il est là, se relit.
    @ObservationIgnored var onDelete: () async -> Void = {}
    @ObservationIgnored private var upkeep: Task<Void, Never>?

    private static let purgeInterval: Duration = .seconds(24 * 60 * 60)

    struct PendingRetention: Equatable {
        let retention: RetentionPolicy
        let count: Int
    }

    /// `openStore` : l'ouvreur commun de `souffle.db` (`SouffleDatabase.meetings`, `SQLiteConnection.prepared`).
    init(openStore: @escaping () throws -> any MeetingStore, notetakerOn: @escaping () -> Bool) {
        self.openStore = openStore
        self.notetakerOn = notetakerOn
    }

    /// Pour le rendu des écrans en image : un nombre posé, sans fichier.
    static func preview(count: Int) -> StoredMeetings {
        let stored = StoredMeetings(openStore: { InMemoryMeetingStore() }, notetakerOn: { false })
        stored.count = count
        return stored
    }

    func refresh() async {
        do {
            count = try await openStore().list().count
        } catch {
            Log.meetings.error("Meeting store unreadable: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// « Supprimer toutes les réunions » (Confidentialité), après confirmation.
    func deleteAll() async {
        do {
            try await openStore().deleteAll()
        } catch {
            Log.meetings.error("Deleting all meetings failed: \(error.localizedDescription, privacy: .public)")
        }
        await refresh()
        await onDelete()
    }

    // MARK: - Conservation

    /// Une durée plus courte qui supprimerait des réunions attend une confirmation (`pendingRetention`) ; sinon elle
    /// s'applique tout de suite. « Annuler » laisse l'ancienne durée, rien n'est écrit.
    func choose(_ retention: RetentionPolicy, apply: @escaping (RetentionPolicy) -> Void) async {
        let doomed: Int
        do {
            doomed = retention.expired(try await openStore().list(), now: Date()).count
        } catch {
            Log.meetings.error("Meeting store unreadable: \(error.localizedDescription, privacy: .public)")
            return
        }
        if doomed == 0 {
            apply(retention)
        } else {
            pendingRetention = PendingRetention(retention: retention, count: doomed)
        }
    }

    /// Au lancement puis toutes les 24 h, tant que le Notetaker est allumé ou qu'il reste des réunions. Relancée quand
    /// le Notetaker s'allume ou que la durée change.
    func keepPurging() {
        upkeep?.cancel()
        upkeep = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let result = await purge()
                guard result.purgeAgain(notetakerOn: notetakerOn()) else { return }
                try? await Task.sleep(for: Self.purgeInterval)
            }
        }
    }

    /// Une erreur de lecture : on réessaiera au prochain passage, comme s'il restait des réunions.
    private func purge() async -> PurgeResult {
        do {
            let result = try await Preferences.meetingRetention.purge(try openStore(), now: Date())
            count = result.remaining
            if result.deleted > 0 {
                Log.meetings.notice("\(result.deleted, privacy: .public) meetings deleted by the retention setting")
                await onDelete()
            }
            return result
        } catch {
            Log.meetings.error("Retention purge failed: \(error.localizedDescription, privacy: .public)")
            return PurgeResult(deleted: 0, remaining: 1)
        }
    }
}
