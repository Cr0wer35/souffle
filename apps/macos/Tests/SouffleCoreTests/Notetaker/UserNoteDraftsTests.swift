import Foundation
import Testing
@testable import SouffleCore

/// Les notes tapées sur la page d'une réunion : aucune frappe ne se perd.
@MainActor
@Suite("User note drafts")
struct UserNoteDraftsTests {
    /// Un stockage qu'on peut faire refuser, ou retenir au milieu d'une écriture.
    @MainActor
    private final class Store {
        var written: [String] = []
        var error: (any Error)?
        var beforeWriting: () async -> Void = {}

        func save(_ text: String) async throws {
            await beforeWriting()
            if let error { throw error }
            written.append(text)
        }
    }

    private let record = MeetingRecord(startedAt: Date(timeIntervalSince1970: 0), title: "Point", userNotes: "avant")
    private let store = Store()

    private func drafts(delay: Duration = .seconds(60)) -> UserNoteDrafts {
        UserNoteDrafts(delay: delay) { [store] text, _ in try await store.save(text) }
    }

    @Test func theTypedTextShowsAtOnceAndIsWrittenOnFlush() async {
        let drafts = drafts()
        #expect(drafts.text(of: record) == "avant")
        drafts.type("après", for: record.id)
        #expect(drafts.text(of: record) == "après")
        await drafts.flush()
        await drafts.flush()
        #expect(store.written == ["après"])
        // Une liste relue avant l'écriture ne ramène pas l'ancien texte.
        #expect(drafts.text(of: record) == "après")
    }

    @Test func itIsWrittenByItselfWhileTyping() async throws {
        let drafts = drafts(delay: .milliseconds(10))
        drafts.type("a", for: record.id)
        for _ in 0..<200 where store.written.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        #expect(store.written == ["a"])
    }

    @Test func whatIsTypedDuringAWriteIsWrittenNext() async {
        let drafts = drafts()
        drafts.type("a", for: record.id)
        store.beforeWriting = { [store, record] in
            store.beforeWriting = {}
            drafts.type("ab", for: record.id)
        }
        await drafts.flush()
        await drafts.flush()
        #expect(store.written == ["a", "ab"])
    }

    @Test func aRefusedWriteIsSaidAndTriedAgain() async {
        let drafts = drafts()
        store.error = CocoaError(.fileWriteOutOfSpace)
        drafts.type("a", for: record.id)
        await drafts.flush()
        #expect(drafts.isRefused(record.id))
        #expect(drafts.text(of: record) == "a")
        store.error = nil
        await drafts.flush()
        #expect(store.written == ["a"] && !drafts.isRefused(record.id))
    }

    @Test func aDeletedMeetingIsForgotten() async {
        let drafts = drafts()
        store.error = MeetingStoreError.notFound(record.id)
        drafts.type("a", for: record.id)
        await drafts.flush()
        #expect(!drafts.isRefused(record.id))
        #expect(drafts.text(of: record) == "avant")
    }

    /// Une autre réunion bien écrite ne fait pas croire que celle-ci l'est.
    @Test func eachMeetingSaysItsOwnRefusal() async {
        let other = UUID()
        let drafts = UserNoteDrafts(delay: .seconds(60)) { [record] _, id in
            if id == record.id { throw CocoaError(.fileWriteOutOfSpace) }
        }
        drafts.type("a", for: record.id)
        drafts.type("b", for: other)
        await drafts.flush()
        #expect(drafts.isRefused(record.id) && !drafts.isRefused(other))
        drafts.forget(record.id)
        #expect(!drafts.isRefused(record.id))
    }
}
