import SouffleCore
import Testing

@Suite("Meeting silence")
struct MeetingSilenceTests {
    /// Une lecture par seconde de `from` à `to` compris ; rend les actions, avec leur instant.
    private func run(_ silence: inout MeetingSilence, from: Int, to: Int, mayStop: Bool = true) -> [Int: MeetingSilence.Action] {
        var actions: [Int: MeetingSilence.Action] = [:]
        for second in from...to { actions[second] = silence.tick(at: Double(second), mayStop: mayStop) }
        return actions
    }

    @Test("Asks after three minutes, stops five minutes later")
    func forgotten() {
        var silence = MeetingSilence(at: 0)
        #expect(run(&silence, from: 1, to: 480) == [180: .ask(stopsAlone: true), 480: .stop])
    }

    @Test("A word starts the wait again, and takes the question away")
    func words() {
        var silence = MeetingSilence(at: 0)
        #expect(run(&silence, from: 1, to: 170).isEmpty)
        #expect(silence.activity(at: 170) == nil)
        #expect(run(&silence, from: 171, to: 400) == [350: .ask(stopsAlone: true)])
        #expect(silence.activity(at: 400) == .withdraw)
        #expect(run(&silence, from: 401, to: 579).isEmpty)
    }

    @Test("« Continuer » leaves the meeting alone for a quarter of an hour, or until someone speaks")
    func keepRecording() {
        var silence = MeetingSilence(at: 0)
        _ = run(&silence, from: 1, to: 200)
        silence.keepRecording(at: 200)
        #expect(run(&silence, from: 201, to: 1_100) == [1_100: .ask(stopsAlone: true)])
        silence.keepRecording(at: 1_100)
        #expect(run(&silence, from: 1_101, to: 1_200).isEmpty)
        #expect(silence.activity(at: 1_200) == nil)
        #expect(run(&silence, from: 1_201, to: 1_380) == [1_380: .ask(stopsAlone: true)])
    }

    @Test("During a call that goes on, it only asks")
    func inCall() {
        var silence = MeetingSilence(at: 0)
        #expect(run(&silence, from: 1, to: 3_000, mayStop: false) == [180: .ask(stopsAlone: false)])
        // La carte n'a pas annoncé d'arrêt : il n'y en a pas, même si plus rien ne le retient.
        #expect(run(&silence, from: 3_001, to: 6_000).isEmpty)
    }

    @Test("The Mac asleep is neither silence nor time to answer")
    func asleep() {
        var silence = MeetingSilence(at: 0)
        #expect(run(&silence, from: 1, to: 190) == [180: .ask(stopsAlone: true)])
        // Capot fermé dix minutes, la question affichée : au réveil elle part, et l'attente recommence.
        #expect(run(&silence, from: 790, to: 969) == [790: .withdraw])
        #expect(run(&silence, from: 970, to: 1_270) == [970: .ask(stopsAlone: true), 1_270: .stop])
        var quiet = MeetingSilence(at: 0)
        #expect(run(&quiet, from: 1, to: 100).isEmpty)
        #expect(run(&quiet, from: 700, to: 879).isEmpty)
    }

    @Test("What was announced waits if the meeting turns out to go on")
    func callSeenAfterTheQuestion() {
        var silence = MeetingSilence(at: 0)
        #expect(run(&silence, from: 1, to: 200) == [180: .ask(stopsAlone: true)])
        #expect(run(&silence, from: 201, to: 900, mayStop: false).isEmpty)
    }
}
