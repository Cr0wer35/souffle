import Foundation
import Testing
@testable import SouffleCore

@Suite("AudioTimeline")
struct AudioTimelineTests {
    private let chunk = 100 * ReplayBuffer.bytesPerMillisecond

    @Test func firstChunkAnchorsTheSessionAtItsStart() {
        var timeline = AudioTimeline()
        #expect(timeline.lastArrivalMs == nil)
        #expect(timeline.place(bytes: chunk, arrivedAtMs: 2_100) == .start(anchorMs: 2_000))
        #expect(timeline.lastArrivalMs == 2_100)
    }

    @Test func steadyAudioStaysInOneSessionForAnHour() {
        var timeline = AudioTimeline()
        _ = timeline.place(bytes: chunk, arrivedAtMs: 100)
        // Une heure, l'horloge audio en retard de 400 ms à la fin et chaque morceau livré avec 80 ms de gigue.
        for index in 1..<36_000 {
            let arrival = (index + 1) * 100 + index / 90 + (index % 2 == 0 ? 80 : 0)
            #expect(timeline.place(bytes: chunk, arrivedAtMs: arrival) == .same)
        }
    }

    @Test func lateUnderTheThresholdIsNotAHole() {
        var timeline = AudioTimeline()
        _ = timeline.place(bytes: chunk, arrivedAtMs: 100)
        #expect(timeline.place(bytes: chunk, arrivedAtMs: 1_100) == .same)
    }

    @Test func restartedCaptureOpensASessionAtTheRealTime() {
        var timeline = AudioTimeline()
        _ = timeline.place(bytes: chunk, arrivedAtMs: 10_100)
        _ = timeline.place(bytes: chunk, arrivedAtMs: 10_200)
        // Rien pendant 1,5 s (AirPods branchés) : l'audio reçu s'arrête à 10 200, la capture reprend à 11 700.
        #expect(timeline.place(bytes: chunk, arrivedAtMs: 11_800) == .afterHole(fromMs: 10_200, toMs: 11_700))
        // La nouvelle session compte depuis 11 700 : la suite est continue.
        #expect(timeline.place(bytes: chunk, arrivedAtMs: 11_900) == .same)
        #expect(timeline.place(bytes: chunk, arrivedAtMs: 14_000) == .afterHole(fromMs: 11_900, toMs: 13_900))
    }

    @Test func audioArrivingInABurstIsNeverAHole() {
        var timeline = AudioTimeline()
        _ = timeline.place(bytes: chunk, arrivedAtMs: 100)
        for _ in 0..<20 {
            #expect(timeline.place(bytes: chunk, arrivedAtMs: 150) == .same)
        }
        #expect(timeline.place(bytes: chunk, arrivedAtMs: 2_300) == .same)
    }
}
