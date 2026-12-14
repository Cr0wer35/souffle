import Testing
@testable import SouffleCore

/// Les mots en train d'être dits, en gris sous la transcription : jamais deux fois à l'écran, jamais restés là.
@Suite("LivePartials")
struct LivePartialsTests {
    private func partial(_ text: String) -> TranscriberOutput { .event(.partial(text: text), sessionOffsetMs: 0, receivedAtMs: 0) }
    private let committed = TranscriberOutput.event(.committed(text: "x", segmentIndex: 0), sessionOffsetMs: 0, receivedAtMs: 0)
    private let diarized = TranscriberOutput.event(.diarized(segmentIndex: 0, text: "x", words: []), sessionOffsetMs: 0, receivedAtMs: 0)
    private let timestamped = TranscriberOutput.event(.committedWithTimestamps(text: "x", words: []), sessionOffsetMs: 0, receivedAtMs: 0)

    @Test func theOthersComeBeforeMeSoThatAnEchoNeverShowsAsMine() {
        var partials = LivePartials()
        partials.apply(partial("on valide"), from: .microphone, wrote: false)
        #expect(partials.current == .init(source: .microphone, text: "on valide"))
        partials.apply(partial("On valide le budget"), from: .system, wrote: false)
        #expect(partials.current == .init(source: .system, text: "On valide le budget"))
    }

    @Test func wordsStayUntilTheirTextIsWritten() {
        var partials = LivePartials()
        partials.apply(partial("On valide"), from: .system, wrote: false)
        partials.apply(committed, from: .system, wrote: false)
        #expect(partials.current?.text == "On valide")
        partials.apply(diarized, from: .system, wrote: true)
        #expect(partials.current == nil)
    }

    /// La phrase suivante a commencé avant que la précédente soit écrite : elle reste.
    @Test func theNextSentenceIsNotErasedByTheOneBefore() {
        var partials = LivePartials()
        partials.apply(partial("On valide"), from: .microphone, wrote: false)
        partials.apply(committed, from: .microphone, wrote: false)
        partials.apply(partial("Et ensuite"), from: .microphone, wrote: false)
        partials.apply(timestamped, from: .microphone, wrote: true)
        #expect(partials.current?.text == "Et ensuite")
    }

    /// Le son des 20 dernières secondes est renvoyé : ce qui est déjà écrit ne réapparaît pas en gris.
    @Test func afterAReconnectionNothingShowsUntilSomethingNewIsWritten() {
        var partials = LivePartials()
        partials.apply(partial("On valide"), from: .system, wrote: false)
        partials.apply(.connectionLost, from: .system, wrote: false)
        #expect(partials.current == nil)
        partials.apply(.sessionRestarted(offsetMs: 0), from: .system, wrote: false)
        partials.apply(partial("On valide"), from: .system, wrote: false)
        partials.apply(committed, from: .system, wrote: false)
        partials.apply(diarized, from: .system, wrote: false)
        partials.apply(partial("le budget"), from: .system, wrote: false)
        #expect(partials.current == nil)
        partials.apply(committed, from: .system, wrote: false)
        partials.apply(diarized, from: .system, wrote: true)
        partials.apply(partial("Parfait"), from: .system, wrote: false)
        #expect(partials.current?.text == "Parfait")
    }

    @Test func theEndOfASourceOrAPauseClearsIt() {
        var partials = LivePartials()
        partials.apply(partial("a"), from: .system, wrote: false)
        partials.apply(partial("b"), from: .microphone, wrote: false)
        partials.apply(.ended, from: .system, wrote: false)
        #expect(partials.current?.text == "b")
        partials.clear()
        #expect(partials.current == nil)
    }
}
