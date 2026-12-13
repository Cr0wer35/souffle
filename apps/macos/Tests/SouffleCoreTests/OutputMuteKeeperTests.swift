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
        /// Accepte un réglage sans l'avoir encore pris.
        var isSlow = false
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
            if !isSlow { controls[uid]?.isMuted = isMuted }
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
        keeper.dictationEnded(at: start)
        #expect(outputs.isMuted("speakers") == false)
        #expect(outputs.saved.isEmpty)
    }

    @Test("A device without mute gets its volume back")
    func volume() {
        outputs.controls["speakers"] = OutputControls(isMuted: nil, volume: 0.5)
        var keeper = keeper()
        #expect(keeper.dictationStarted(at: start) == .cut)
        #expect(outputs.controls["speakers"]?.volume == 0)
        keeper.dictationEnded(at: start)
        #expect(outputs.controls["speakers"]?.volume == 0.5)
    }

    @Test("Two close dictations: the second keeps the first one's note")
    func closeDictations() {
        var keeper = keeper()
        _ = keeper.dictationStarted(at: start)
        #expect(keeper.dictationStarted(at: start + 1) == .cut)
        keeper.dictationEnded(at: start + 1)
        #expect(outputs.isMuted("speakers") == false)
    }

    @Test("Headphones lost while speaking, then a dictation on the speakers: both come back")
    func lostOutput() {
        outputs.current = "airpods"
        var keeper = keeper()
        _ = keeper.dictationStarted(at: start)
        outputs.unplugged = ["airpods"]
        outputs.current = "speakers"
        keeper.dictationEnded(at: start)
        _ = keeper.dictationStarted(at: start + 60)
        keeper.dictationEnded(at: start + 60)
        #expect(outputs.isMuted("speakers") == false)
        #expect(!keeper.needsRetry)
        outputs.unplugged = []
        keeper.giveBackPending(at: start + 60)
        #expect(outputs.isMuted("airpods") == false)
        #expect(outputs.saved.isEmpty)
    }

    @Test("Headphones back during another dictation stay silent until it ends")
    func backWhileDictating() {
        outputs.current = "airpods"
        var keeper = keeper()
        _ = keeper.dictationStarted(at: start)
        keeper.giveBackPending(at: start)
        #expect(outputs.isMuted("airpods") == true)
    }

    @Test("A device that does not answer, or refuses, is tried again")
    func failedGiveBack() {
        var keeper = keeper()
        _ = keeper.dictationStarted(at: start)
        outputs.isDeaf = true
        keeper.dictationEnded(at: start)
        #expect(keeper.needsRetry)
        outputs.isDeaf = false
        outputs.refusesWrites = true
        keeper.giveBackPending(at: start)
        #expect(keeper.needsRetry)
        outputs.refusesWrites = false
        keeper.giveBackPending(at: start)
        #expect(outputs.isMuted("speakers") == false)
        #expect(!keeper.needsRetry)
    }

    @Test("Sound turned back on by the user while speaking, then off: nothing is touched after")
    func userChoice() {
        var keeper = keeper()
        _ = keeper.dictationStarted(at: start)
        outputs.controls["speakers"]?.isMuted = false
        keeper.dictationEnded(at: start + 1)
        keeper.giveBackPending(at: start + 1.5)
        outputs.controls["speakers"]?.isMuted = true
        #expect(keeper.dictationStarted(at: start + 60) == .alreadySilent)
        keeper.dictationEnded(at: start + 60)
        #expect(outputs.isMuted("speakers") == true)
    }

    /// Relecture de 8a1f7be : la touche muet, pressée sans savoir que Souffle a déjà coupé, rallume ; pressée encore, elle coupe.
    @Test("Sound turned on then off by the user during the dictation stays off", arguments: [true, false])
    func userTogglesWhileSpeaking(hasMute: Bool) {
        if !hasMute { outputs.controls["speakers"] = OutputControls(isMuted: nil, volume: 0.5) }
        var keeper = keeper()
        _ = keeper.dictationStarted(at: start)
        let cut = outputs.controls["speakers"]
        outputs.controls["speakers"] = OutputControls(isMuted: hasMute ? false : nil, volume: 0.3)
        keeper.soundChanged(on: "speakers", at: start + 2)
        #expect(keeper.awaitsRecheck)
        keeper.giveBackPending(at: start + 2.4)
        #expect(!keeper.awaitsRecheck)
        outputs.controls["speakers"] = cut
        keeper.soundChanged(on: "speakers", at: start + 3)
        keeper.dictationEnded(at: start + 4)
        #expect(outputs.controls["speakers"] == cut)
        #expect(outputs.saved.isEmpty)
    }

    /// Les AirPods changent de profil quand leur micro s'ouvre : leur muet peut se lire « éteint » un instant.
    @Test("An output heard for a moment, by itself, is not the user's choice")
    func heardForAMoment() {
        var keeper = keeper()
        _ = keeper.dictationStarted(at: start)
        outputs.controls["speakers"]?.isMuted = false
        keeper.soundChanged(on: "speakers", at: start + 2)
        outputs.controls["speakers"]?.isMuted = true
        keeper.soundChanged(on: "speakers", at: start + 2.2)
        keeper.giveBackPending(at: start + 2.35)
        keeper.dictationEnded(at: start + 4)
        #expect(outputs.isMuted("speakers") == false)
    }

    /// Relecture de 8b26b28 : Core Audio rend la main avant que le réglage ne soit pris ; un champ mot de passe annule la
    /// dictée aussitôt.
    @Test("A cut that lands after the dictation was cancelled is given back")
    func cutLandsAfterTheEnd() {
        outputs.isSlow = true
        var keeper = keeper()
        #expect(keeper.dictationStarted(at: start) == .cut)
        keeper.dictationEnded(at: start)
        #expect(keeper.needsRetry)
        outputs.isSlow = false
        outputs.controls["speakers"]?.isMuted = true
        keeper.soundChanged(on: "speakers", at: start + 0.3)
        #expect(outputs.isMuted("speakers") == false)
        #expect(outputs.saved.isEmpty)
    }

    @Test("A cut that never lands is forgotten once the retries are over")
    func cutNeverLands() {
        outputs.isSlow = true
        var keeper = keeper()
        _ = keeper.dictationStarted(at: start)
        keeper.dictationEnded(at: start + 1)
        keeper.giveUp()
        #expect(!keeper.needsRetry)
        #expect(outputs.saved.isEmpty)
    }

    @Test("Giving up keeps the note of an output that is still cut, or does not answer", arguments: [true, false])
    func givingUpKeepsWhatIsCut(isDeaf: Bool) {
        var keeper = keeper()
        _ = keeper.dictationStarted(at: start)
        outputs.refusesWrites = true
        outputs.isDeaf = isDeaf
        keeper.dictationEnded(at: start)
        keeper.giveUp()
        #expect(outputs.saved.map(\.deviceUID) == ["speakers"])
    }

    /// Un casque qui revient s'annonce parfois avec le son, puis reprend le réglage muet que Souffle lui a laissé.
    @Test("Headphones back, first heard then muted again, get their sound back", arguments: [true, false])
    func backHeardThenMuted(dictationEndsBetween: Bool) {
        outputs.current = "airpods"
        var keeper = keeper()
        _ = keeper.dictationStarted(at: start)
        outputs.unplugged = ["airpods"]
        keeper.giveBackPending(at: start + 1)
        outputs.unplugged = []
        outputs.controls["airpods"]?.isMuted = false
        keeper.giveBackPending(at: start + 2)
        if dictationEndsBetween { keeper.dictationEnded(at: start + 2.1) }
        outputs.controls["airpods"]?.isMuted = true
        if dictationEndsBetween { keeper.giveBackPending(at: start + 2.6) } else { keeper.dictationEnded(at: start + 3) }
        #expect(outputs.isMuted("airpods") == false)
        #expect(outputs.saved.isEmpty)
    }

    @Test("After a crash, the next launch gives the sound back, unless it is too old to be trusted")
    func crash() {
        var first = keeper()
        _ = first.dictationStarted(at: start)
        var late = keeper(after: 2 * 3600)
        late.giveBackPending(at: start + 2 * 3600)
        #expect(outputs.isMuted("speakers") == true)
        #expect(outputs.saved.isEmpty)

        outputs.controls["speakers"]?.isMuted = false
        var second = keeper()
        _ = second.dictationStarted(at: start)
        var relaunched = keeper(after: 60)
        relaunched.giveBackPending(at: start + 60)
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
        evening.dictationEnded(at: start)
        var morning = keeper(after: 14 * 3600)
        morning.giveBackPending(at: start + 14 * 3600)
        outputs.unplugged = []
        morning.giveBackPending(at: start + 14 * 3600)
        #expect(outputs.isMuted("airpods") == false)
        #expect(outputs.saved.isEmpty)
    }

    @Test("Headphones lost while speaking, then a crash before the end: their sound still comes back the next day")
    func crashAfterLoss() {
        outputs.current = "airpods"
        var evening = keeper()
        _ = evening.dictationStarted(at: start)
        outputs.unplugged = ["airpods"]
        evening.giveBackPending(at: start)
        var morning = keeper(after: 14 * 3600)
        outputs.unplugged = []
        morning.giveBackPending(at: start + 14 * 3600)
        #expect(outputs.isMuted("airpods") == false)
    }

    @Test("Headphones back, dictated on, then a crash: days later the user's own mute is kept", arguments: [true, false])
    func crashAfterReturn(deviceEventSeen: Bool) {
        outputs.current = "airpods"
        var first = keeper()
        _ = first.dictationStarted(at: start)
        outputs.unplugged = ["airpods"]
        first.dictationEnded(at: start)
        outputs.unplugged = []
        if !deviceEventSeen { _ = first.dictationStarted(at: start + 60) } else {
            outputs.isDeaf = true
            _ = first.dictationStarted(at: start + 60)
            outputs.isDeaf = false
            first.giveBackPending(at: start + 60)
        }
        var later = keeper(after: 72 * 3600)
        later.giveBackPending(at: start + 72 * 3600)
        #expect(outputs.isMuted("airpods") == true)
        #expect(outputs.saved.isEmpty)
    }

    /// Relecture de bbc72b1 : la note perdait sa marque « débranchée » en gardant la date de la veille, donc déjà périmée.
    @Test("Lost yesterday, back this morning, then a crash: the relaunch gives the sound back", arguments: [true, false])
    func crashSoonAfterReturn(isDeafOnReturn: Bool) {
        outputs.current = "airpods"
        var first = keeper()
        _ = first.dictationStarted(at: start)
        outputs.unplugged = ["airpods"]
        first.dictationEnded(at: start)
        outputs.unplugged = []
        outputs.isDeaf = isDeafOnReturn
        let morning = TimeInterval(14 * 3600)
        _ = first.dictationStarted(at: start + morning)
        outputs.isDeaf = false
        // Sans réponse, rien n'a été vu : la note vaut encore le lendemain.
        var relaunched = keeper(after: morning + (isDeafOnReturn ? 24 * 3600 : 60))
        relaunched.giveBackPending(at: start + morning + (isDeafOnReturn ? 24 * 3600 : 60))
        #expect(outputs.isMuted("airpods") == false)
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
