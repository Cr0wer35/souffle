import Foundation
import Testing
@testable import SouffleCore

/// Le son de l'utilisateur doit toujours revenir, et ne jamais revenir contre son choix (relecture du 2026-12-13).
@Suite("OutputMuteKeeper")
struct OutputMuteKeeperTests {
    private final class FakeOutputs: AudioOutputs {
        var current: String? = "speakers"
        var controls = ["speakers": OutputControls(isMuted: false, volume: 0.5), "airpods": OutputControls(isMuted: false, volume: 0.4)]
        var unplugged: Set<String> = []
        var isDeaf = false
        var refusesWrites = false
        /// Ce qui était enregistré au moment de chaque écriture.
        var savedAtWrite: [[OutputCutRecord]] = []
        var saved: [OutputCutRecord] = []

        func currentUID() -> String? { current }

        func controls(of uid: String) -> OutputControls? {
            if unplugged.contains(uid) { return nil }
            return isDeaf ? OutputControls(isMuted: nil, volume: nil) : controls[uid]
        }

        func setMuted(_ isMuted: Bool, on uid: String) -> Bool {
            savedAtWrite.append(saved)
            guard !refusesWrites else { return false }
            controls[uid]?.isMuted = isMuted
            return true
        }

        func setVolume(_ volume: Float, on uid: String) -> Bool {
            savedAtWrite.append(saved)
            guard !refusesWrites else { return false }
            controls[uid]?.volume = volume
            return true
        }

        func isMuted(_ uid: String) -> Bool? { controls[uid]?.isMuted }
    }

    private let outputs = FakeOutputs()
    private let start = Date(timeIntervalSince1970: 1_000_000)

    private func keeper(after seconds: TimeInterval = 0) -> OutputMuteKeeper<FakeOutputs> {
        OutputMuteKeeper(outputs: outputs, saved: outputs.saved, now: start + seconds) { [outputs] in outputs.saved = $0 }
    }

    @Test("Cut while speaking, back after, and noted before the cut")
    func dictation() {
        var keeper = keeper()
        #expect(keeper.dictationStarted(at: start) == .cut)
        #expect(outputs.isMuted("speakers") == true)
        #expect(outputs.savedAtWrite.first?.map(\.deviceUID) == ["speakers"])
        keeper.dictationEnded()
        #expect(outputs.isMuted("speakers") == false)
        #expect(outputs.saved.isEmpty)
    }

    @Test("A device without mute gets its volume back")
    func volume() {
        outputs.controls["speakers"] = OutputControls(isMuted: nil, volume: 0.5)
        var keeper = keeper()
        #expect(keeper.dictationStarted(at: start) == .cut)
        #expect(outputs.controls["speakers"]?.volume == 0)
        keeper.dictationEnded()
        #expect(outputs.controls["speakers"]?.volume == 0.5)
    }

    @Test("Two close dictations: the second keeps the first one's note")
    func closeDictations() {
        var keeper = keeper()
        _ = keeper.dictationStarted(at: start)
        #expect(keeper.dictationStarted(at: start + 1) == .cut)
        keeper.dictationEnded()
        #expect(outputs.isMuted("speakers") == false)
    }

    @Test("Headphones lost while speaking, then a dictation on the speakers: both come back")
    func lostOutput() {
        outputs.current = "airpods"
        var keeper = keeper()
        _ = keeper.dictationStarted(at: start)
        outputs.unplugged = ["airpods"]
        outputs.current = "speakers"
        keeper.dictationEnded()
        _ = keeper.dictationStarted(at: start + 60)
        keeper.dictationEnded()
        #expect(outputs.isMuted("speakers") == false)
        #expect(!keeper.needsRetry)
        outputs.unplugged = []
        keeper.giveBackPending()
        #expect(outputs.isMuted("airpods") == false)
        #expect(outputs.saved.isEmpty)
    }

    @Test("Headphones back during another dictation stay silent until it ends")
    func backWhileDictating() {
        outputs.current = "airpods"
        var keeper = keeper()
        _ = keeper.dictationStarted(at: start)
        keeper.giveBackPending()
        #expect(outputs.isMuted("airpods") == true)
    }

    @Test("A device that does not answer, or refuses, is tried again")
    func failedGiveBack() {
        var keeper = keeper()
        _ = keeper.dictationStarted(at: start)
        outputs.isDeaf = true
        keeper.dictationEnded()
        #expect(keeper.needsRetry)
        outputs.isDeaf = false
        outputs.refusesWrites = true
        keeper.giveBackPending()
        #expect(keeper.needsRetry)
        outputs.refusesWrites = false
        keeper.giveBackPending()
        #expect(outputs.isMuted("speakers") == false)
        #expect(!keeper.needsRetry)
    }

    @Test("Sound turned back on by the user while speaking, then off: nothing is touched after")
    func userChoice() {
        var keeper = keeper()
        _ = keeper.dictationStarted(at: start)
        outputs.controls["speakers"]?.isMuted = false
        keeper.dictationEnded()
        outputs.controls["speakers"]?.isMuted = true
        #expect(keeper.dictationStarted(at: start + 60) == .alreadySilent)
        keeper.dictationEnded()
        #expect(outputs.isMuted("speakers") == true)
    }

    @Test("After a crash, the next launch gives the sound back, unless it is too old to be trusted")
    func crash() {
        var first = keeper()
        _ = first.dictationStarted(at: start)
        var late = keeper(after: 2 * 3600)
        late.giveBackPending()
        #expect(outputs.isMuted("speakers") == true)
        #expect(outputs.saved.isEmpty)

        outputs.controls["speakers"]?.isMuted = false
        var second = keeper()
        _ = second.dictationStarted(at: start)
        var relaunched = keeper(after: 60)
        relaunched.giveBackPending()
        #expect(outputs.isMuted("speakers") == false)
        #expect(outputs.saved.isEmpty)
    }

    /// Relecture du 2026-12-13 : le soir, les AirPods se coupent pendant une dictée, puis le Mac s'éteint.
    @Test("Headphones still away when Souffle quits get their sound back the next day")
    func lostUntilTheNextDay() {
        outputs.current = "airpods"
        var evening = keeper()
        _ = evening.dictationStarted(at: start)
        outputs.unplugged = ["airpods"]
        evening.dictationEnded()
        var morning = keeper(after: 14 * 3600)
        morning.giveBackPending()
        outputs.unplugged = []
        morning.giveBackPending()
        #expect(outputs.isMuted("airpods") == false)
        #expect(outputs.saved.isEmpty)
    }

    @Test("Headphones lost while speaking, then a crash before the end: their sound still comes back the next day")
    func crashAfterLoss() {
        outputs.current = "airpods"
        var evening = keeper()
        _ = evening.dictationStarted(at: start)
        outputs.unplugged = ["airpods"]
        evening.giveBackPending()
        var morning = keeper(after: 14 * 3600)
        outputs.unplugged = []
        morning.giveBackPending()
        #expect(outputs.isMuted("airpods") == false)
    }

    @Test("Headphones back, dictated on, then a crash: days later the user's own mute is kept", arguments: [true, false])
    func crashAfterReturn(deviceEventSeen: Bool) {
        outputs.current = "airpods"
        var first = keeper()
        _ = first.dictationStarted(at: start)
        outputs.unplugged = ["airpods"]
        first.dictationEnded()
        outputs.unplugged = []
        if !deviceEventSeen { _ = first.dictationStarted(at: start + 60) } else {
            outputs.isDeaf = true
            _ = first.dictationStarted(at: start + 60)
            outputs.isDeaf = false
            first.giveBackPending()
        }
        var later = keeper(after: 72 * 3600)
        later.giveBackPending()
        #expect(outputs.isMuted("airpods") == true)
        #expect(outputs.saved.isEmpty)
    }

    @Test("A refused cut leaves no note")
    func refusedCut() {
        outputs.refusesWrites = true
        var keeper = keeper()
        #expect(keeper.dictationStarted(at: start) == .refused)
        #expect(outputs.saved.isEmpty)
    }
}
