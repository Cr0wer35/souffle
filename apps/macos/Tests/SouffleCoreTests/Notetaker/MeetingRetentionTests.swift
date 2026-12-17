import Foundation
import Testing
@testable import SouffleCore

/// La purge supprime ce que la durée choisie rend expiré, rien d'autre, et jamais une réunion qu'on enregistre.
@Suite("Meeting retention purge")
struct MeetingRetentionTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func meeting(daysAgo: Double, status: MeetingStatus = .notesReady) -> MeetingRecord {
        MeetingRecord(startedAt: now.addingTimeInterval(-daysAgo * 86_400), title: "\(daysAgo)", status: status)
    }

    @Test func deletesExactlyTheExpiredMeetings() async throws {
        let old = meeting(daysAgo: 31)
        let interrupted = meeting(daysAgo: 400, status: .interrupted)
        let recent = meeting(daysAgo: 29)
        let recording = meeting(daysAgo: 45, status: .recording)
        let store = InMemoryMeetingStore([old, interrupted, recent, recording])
        #expect(try await RetentionPolicy(days: 30).purge(store, now: now) == PurgeResult(deleted: 2, remaining: 2))
        #expect(Set(try await store.list().map(\.id)) == [recent.id, recording.id])
    }

    /// Ce que la confirmation annonce avant de raccourcir la durée : exactement ce que la purge supprimera.
    @Test func theConfirmationCountsWhatThePurgeDeletes() async throws {
        let store = InMemoryMeetingStore([meeting(daysAgo: 100), meeting(daysAgo: 60), meeting(daysAgo: 10),
                                          meeting(daysAgo: 70, status: .recording)])
        let shorter = RetentionPolicy(days: 30)
        let announced = shorter.expired(try await store.list(), now: now).count
        #expect(announced == 2)
        #expect(try await shorter.purge(store, now: now).deleted == announced)
    }

    /// Notetaker éteint, la purge continue tant qu'il reste des réunions : les éteindre ne les garde pas pour toujours.
    @Test func purgingStopsOnlyWhenOffAndNothingIsLeft() {
        #expect(PurgeResult(deleted: 0, remaining: 0).purgeAgain(notetakerOn: true))
        #expect(PurgeResult(deleted: 1, remaining: 3).purgeAgain(notetakerOn: false))
        #expect(PurgeResult(deleted: 2, remaining: 0).purgeAgain(notetakerOn: false) == false)
    }

    /// Une suppression refusée n'arrête pas la purge : les autres partent, l'échec est compté, la réunion refusée
    /// reste et sera retentée au prochain passage, Notetaker éteint compris.
    @Test func aRefusedDeletionDoesNotStopThePurge() async throws {
        let refused = meeting(daysAgo: 50)
        let others = [meeting(daysAgo: 40), meeting(daysAgo: 60)]
        let recent = meeting(daysAgo: 5)
        let store = RefusingStore(InMemoryMeetingStore([refused, recent] + others), refusingDeletes: [refused.id])
        let result = try await RetentionPolicy(days: 30).purge(store, now: now)
        #expect(result == PurgeResult(deleted: 2, failed: 1, remaining: 2))
        #expect(Set(try await store.list().map(\.id)) == [refused.id, recent.id])
        #expect(result.purgeAgain(notetakerOn: false))
    }

    @Test func keepUntilDeletedDeletesNothing() async throws {
        let store = InMemoryMeetingStore([meeting(daysAgo: 3_000)])
        #expect(try await RetentionPolicy.keepUntilDeleted.purge(store, now: now) == PurgeResult(deleted: 0, remaining: 1))
        #expect(try await store.list().count == 1)
    }

    @Test func theChoicesAreTheDecidedOnes() {
        #expect(RetentionPolicy.choices.map(\.days) == [nil, 30, 90, 365])
    }
}

/// La permission « son du Mac » se déduit des captures ; la dernière l'emporte.
@Suite("System audio access")
struct SystemAudioAccessTests {
    @Test func theLastCaptureWins() {
        #expect(SystemAudioAccess.notAsked.after(.soundCaptured) == .works)
        #expect(SystemAudioAccess.notAsked.after(.silentWhileAudioPlays) == .looksBlocked)
        #expect(SystemAudioAccess.looksBlocked.after(.soundCaptured) == .works)
        #expect(SystemAudioAccess.works.after(.silentWhileAudioPlays) == .looksBlocked)
    }

    @Test func rawValuesAreStable() {
        // Gardées d'un lancement à l'autre : un renommage les perdrait.
        #expect([SystemAudioAccess.notAsked, .works, .looksBlocked].map(\.rawValue) == ["not_asked", "works", "looks_blocked"])
    }
}
