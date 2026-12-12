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
        #expect(try await RetentionPolicy(days: 30).purge(store, now: now) == 2)
        #expect(Set(try await store.list().map(\.id)) == [recent.id, recording.id])
    }

    @Test func keepUntilDeletedDeletesNothing() async throws {
        let store = InMemoryMeetingStore([meeting(daysAgo: 3_000)])
        #expect(try await RetentionPolicy.keepUntilDeleted.purge(store, now: now) == 0)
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
