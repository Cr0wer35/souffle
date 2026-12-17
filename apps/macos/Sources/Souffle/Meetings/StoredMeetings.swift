import Foundation
import Observation
import SouffleCore

/// Les réunions gardées sur ce Mac, Notetaker allumé ou non : les compter, toutes les supprimer, appliquer la durée de
/// conservation. Éteindre le Notetaker ne doit pas les garder pour toujours ni empêcher de les effacer.
@MainActor
@Observable
final class StoredMeetings {
    /// Réunions terminées : ce que « Supprimer toutes les réunions » efface (jamais une réunion en cours).
    private(set) var finishedIDs: Set<UUID> = []
    var count: Int { finishedIDs.count }
    /// La dernière suppression qui a échoué, montrée dans Confidentialité jusqu'à ce qu'une suivante réussisse.
    private(set) var failure: Failure?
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

    enum Failure: Equatable {
        case deleteAll
        /// Réunions expirées que la purge n'a pas pu supprimer ; nil : la liste même était illisible.
        case purge(failed: Int?)

        var message: String {
            switch self {
            case .deleteAll:
                "La suppression des réunions a échoué. Réessayez\u{00A0}; si cela persiste, quittez puis relancez Souffle."
            case .purge(1?):
                "Une réunion plus ancienne que la durée de conservation n’a pas pu être supprimée. Nouvel essai dans 24 h ou au prochain lancement."
            case .purge(let failed?):
                "\(failed) réunions plus anciennes que la durée de conservation n’ont pas pu être supprimées. Nouvel essai dans 24 h ou au prochain lancement."
            case .purge(nil):
                "Les réunions n’ont pas pu être lues pour appliquer la durée de conservation. Nouvel essai dans 24 h ou au prochain lancement."
            }
        }
    }

    /// `openStore` : l'ouvreur commun de `souffle.db` (`SouffleDatabase.meetings`, `SQLiteConnection.prepared`).
    init(openStore: @escaping () throws -> any MeetingStore, notetakerOn: @escaping () -> Bool) {
        self.openStore = openStore
        self.notetakerOn = notetakerOn
    }

    /// Pour le rendu des écrans en image : un nombre posé, sans fichier.
    static func preview(count: Int, failure: Failure? = nil) -> StoredMeetings {
        let stored = StoredMeetings(openStore: { InMemoryMeetingStore() }, notetakerOn: { false })
        stored.finishedIDs = Set((0..<count).map { _ in UUID() })
        stored.failure = failure
        return stored
    }

    /// Au lancement seulement, Notetaker allumé ou non : une réunion restée « en cours » a été coupée par un plantage
    /// ou un arrêt forcé. Marquée interrompue, « Supprimer toutes les réunions » peut l'effacer (il épargne les
    /// réunions en cours).
    func markInterruptedAtLaunch() {
        Task {
            do {
                let count = try await openStore().markInterruptedRecordings()
                if count > 0 { Log.meetings.notice("\(count, privacy: .public) recordings marked interrupted at launch") }
            } catch {
                Log.meetings.error("Meeting store unavailable at launch: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    func refresh() async {
        do {
            finishedIDs = Set(try await openStore().list().filter { $0.status != .recording }.map(\.id))
        } catch {
            Log.meetings.error("Meeting store unreadable: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// « Supprimer toutes les réunions » (Confidentialité), après confirmation.
    /// Efface les réunions comptées dans la confirmation, rien d'autre ; un écart (une réunion déjà partie) se journalise.
    func deleteAll(_ ids: Set<UUID>) async {
        do {
            let deleted = try await openStore().deleteAll(ids)
            if deleted != ids.count {
                Log.meetings.notice("Delete all: \(ids.count, privacy: .public) counted, \(deleted, privacy: .public) deleted")
            }
            failure = nil
        } catch {
            Log.meetings.error("Deleting all meetings failed: \(error.localizedDescription, privacy: .public)")
            failure = .deleteAll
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

    /// Une liste illisible ou des suppressions refusées se voient dans Confidentialité ; la purge repasse dans 24 h,
    /// comme s'il restait des réunions.
    private func purge() async -> PurgeResult {
        do {
            let result = try await Preferences.meetingRetention.purge(try openStore(), now: Date())
            await refresh()
            if result.deleted > 0 {
                Log.meetings.notice("\(result.deleted, privacy: .public) meetings deleted by the retention setting")
                await onDelete()
            }
            if result.failed > 0 {
                Log.meetings.error("\(result.failed, privacy: .public) expired meetings could not be deleted")
                failure = .purge(failed: result.failed)
            } else if case .purge = failure {
                failure = nil
            }
            return result
        } catch {
            Log.meetings.error("Retention purge failed: \(error.localizedDescription, privacy: .public)")
            failure = .purge(failed: nil)
            return PurgeResult(deleted: 0, remaining: 1)
        }
    }
}
