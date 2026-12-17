import Foundation
import SouffleCore
import os

/// Une réunion en cours d'enregistrement : sa transcription, ce qui reste à écrire, et la file des écritures.
@MainActor
final class ActiveMeeting {
    let id = UUID()
    let startedAt = Date()
    let startUptime: Double
    let platform: CallPlatform?
    var assembler = TranscriptAssembler()
    var pendingSegments: [TranscriptSegment] = []
    var pendingGaps: [TranscriptGap] = []
    var span: CaptureSpan?
    var failureReason: String?
    /// Le son des autres n'arrive pas (permission refusée) : leur silence ne prouve rien.
    var missesOthers = false
    /// La machine a demandé les notes (arrêt normal) : elles partent une fois la réunion écrite.
    var wantsNotes = false
    /// Ce que la petite fenêtre montre et écrit.
    private(set) lazy var call = LiveCall(id: id) { [weak self] in self?.assembler.segments ?? [] }
    /// Les notes de l'utilisateur telles que le disque les a : le reste est encore à écrire.
    private var storedNotes = ""
    private var gapsCollected = 0
    private var closingSpans: [CaptureSpan] = []
    private let store: any MeetingStore
    /// Ajouts dans l'ordre ; la version finale les attend (`finish`). La création précède tout (`RecordingStart`).
    private var lastWrite: Task<Void, Never>?

    init(store: any MeetingStore, platform: CallPlatform?, startUptime: Double) {
        self.store = store
        self.platform = platform
        self.startUptime = startUptime
    }

    func milliseconds(at uptime: Double) -> Int {
        Int(((uptime - startUptime) * 1000).rounded())
    }

    func record(status: MeetingStatus, endedAt: Date? = nil) -> MeetingRecord {
        MeetingRecord(id: id, startedAt: startedAt, endedAt: endedAt, platform: platform,
                      title: MeetingRecord.defaultTitle(platform: platform), status: status,
                      segments: assembler.segments, gaps: assembler.gaps)
    }

    func collectGaps() {
        pendingGaps += assembler.gaps.dropFirst(gapsCollected)
        gapsCollected = assembler.gaps.count
    }

    func appendPending() {
        guard !pendingSegments.isEmpty || !pendingGaps.isEmpty else { return }
        let (segments, gaps) = (pendingSegments, pendingGaps)
        pendingSegments = []
        pendingGaps = []
        write { [id] store in try await store.append(segments, gaps: gaps, to: id) }
    }

    /// Les notes tapées depuis la dernière écriture réussie. Ratée, elle est refaite au prochain passage, et une
    /// dernière fois avant l'écriture finale.
    func saveNotes() {
        let notes = call.notes
        guard notes != storedNotes else { return }
        write { [id, weak self] store in
            do {
                try await store.saveUserNotes(notes, for: id)
                await self?.notesStored(notes)
            } catch {
                await self?.notesRefused()
                throw error
            }
        }
    }

    /// Les notes que le disque n'a toujours pas ; nil : il a tout.
    var unsavedNotes: String? { call.notes == storedNotes ? nil : call.notes }

    private func notesStored(_ notes: String) {
        storedNotes = notes
        call.notesRefused = false
    }

    private func notesRefused() {
        call.notesRefused = true
    }

    func write(_ operation: @escaping @Sendable (any MeetingStore) async throws -> Void) {
        let previous = lastWrite
        lastWrite = Task { [store] in
            await previous?.value
            do {
                try await operation(store)
            } catch {
                Log.meetings.error("Meeting write failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// L'écriture finale, après toutes les autres. Jamais une recréation : supprimée entre-temps, la réunion le reste.
    func finish(_ record: MeetingRecord) async -> FinalWrite {
        await lastWrite?.value
        saveNotes()
        await lastWrite?.value
        do {
            try await store.finishRecording(record)
            return .written
        } catch MeetingStoreError.notFound {
            return .meetingGone
        } catch {
            Log.meetings.error("Final meeting write failed: \(error.localizedDescription, privacy: .public)")
            // Sans attendre le prochain lancement : comptée, purgeable et supprimable comme les autres.
            do {
                try await store.markInterrupted(record.id)
            } catch {
                Log.meetings.error("Marking the meeting interrupted failed: \(error.localizedDescription, privacy: .public)")
            }
            return .failed
        }
    }

    /// Coupe les captures ; les transcriptions finissent seules après leurs derniers mots.
    func closeSpan(atMs: Int) {
        guard let span else { return }
        for (source, lastSoundMs) in span.close() {
            assembler.captureEnded(atMs: atMs, lastSoundMs: lastSoundMs, from: source, in: span.index)
        }
        closingSpans.append(span)
        self.span = nil
    }

    func waitForTranscriptions(budget: Duration) async {
        await waitForAll(closingSpans.flatMap(\.readers), budget: budget)
    }

    /// Les mots qui ne sont pas encore arrivés ne sont plus attendus.
    func cutTranscriptions() {
        closingSpans.flatMap(\.readers).forEach { $0.cancel() }
    }
}
