import Testing
@testable import SouffleCore

@Suite("TranscriptAssembler")
struct TranscriptAssemblerTests {
    private func word(_ text: String, _ start: Double, _ end: Double, speaker: String? = nil) -> ScribeWord {
        ScribeWord(text: text, speakerID: speaker, startSeconds: start, endSeconds: end)
    }

    private func micEvent(_ words: [ScribeWord], offset: Int = 0, received: Int = 0) -> TranscriberOutput {
        .event(.committedWithTimestamps(text: words.map(\.text).joined(separator: " "), words: words),
               sessionOffsetMs: offset, receivedAtMs: received)
    }

    private func systemEvent(_ index: Int, _ words: [ScribeWord], offset: Int = 0, received: Int = 0) -> TranscriberOutput {
        .event(.diarized(segmentIndex: index, text: words.map(\.text).joined(separator: " "), words: words), sessionOffsetMs: offset, receivedAtMs: received)
    }

    @Test func microphoneSegmentIsTimedFromItsWordsAndTheSessionOffset() {
        var assembler = TranscriptAssembler()
        let new = assembler.apply(micEvent([word("Bonjour", 1.0, 1.4), word("à", 1.5, 1.6), word("tous", 1.6, 2.0)], offset: 10_000), from: .microphone)
        #expect(new == [TranscriptSegment(source: .microphone, startMs: 11_000, endMs: 12_000, text: "Bonjour à tous")])
    }

    @Test func diarizedWordsAreSplitBySpeaker() {
        var assembler = TranscriptAssembler()
        let new = assembler.apply(systemEvent(0, [
            word("Salut", 0.0, 0.4, speaker: "speaker_0"), word("ça", 0.5, 0.6, speaker: "speaker_0"),
            word("Oui", 0.8, 1.0, speaker: "speaker_1"), word("hmm", 1.1, 1.2, speaker: nil),
        ]), from: .system)
        #expect(new.map(\.speakerIndex) == [0, 1, nil])
        #expect(new.map(\.text) == ["Salut ça", "Oui", "hmm"])
    }

    @Test func eventsThatDoNotCarryTheSourceTextAreIgnored() {
        var assembler = TranscriptAssembler()
        // Avec la diarisation, le texte fait foi dans `diarized_transcript`, pas dans `committed_transcript`.
        #expect(assembler.apply(.event(.committed(text: "Hello.", segmentIndex: 0), sessionOffsetMs: 0, receivedAtMs: 500), from: .system).isEmpty)
        #expect(assembler.apply(.event(.partial(text: "Hel"), sessionOffsetMs: 0, receivedAtMs: 100), from: .microphone).isEmpty)
        #expect(assembler.segments.isEmpty)
    }

    @Test func plainKindIsTimedOnArrival() {
        var assembler = TranscriptAssembler(commitKinds: [.microphone: .plain])
        let new = assembler.apply(.event(.committed(text: " Bonjour ", segmentIndex: nil), sessionOffsetMs: 0, receivedAtMs: 4_200), from: .microphone)
        #expect(new == [TranscriptSegment(source: .microphone, startMs: 4_200, endMs: 4_200, text: "Bonjour")])
    }

    @Test func wordsWithoutTimesUseTheArrivalTime() {
        var assembler = TranscriptAssembler()
        let new = assembler.apply(systemEvent(0, [ScribeWord(text: "Hello.", speakerID: "speaker_0")], offset: 0, received: 7_000), from: .system)
        #expect(new.first?.startMs == 7_000)
    }

    /// Un texte sans mot daté (un rire) est placé à son arrivée, après le début de la phrase suivante.
    @Test(arguments: TranscriptSource.allCases)
    func aTextWithoutTimesNeverHidesTheWordsThatFollow(source: TranscriptSource) {
        var assembler = TranscriptAssembler()
        let laugh: ScribeEvent = source == .system ? .diarized(segmentIndex: 0, text: "(rires)", words: [])
                                                   : .committedWithTimestamps(text: "(rires)", words: [])
        assembler.apply(.event(laugh, sessionOffsetMs: 0, receivedAtMs: 9_000), from: source)
        let next = source == .system ? systemEvent(1, [word("Donc", 7.5, 7.9)], received: 12_000) : micEvent([word("Donc", 7.5, 7.9)], received: 12_000)
        assembler.apply(next, from: source)
        #expect(assembler.segments.map(\.text) == ["Donc", "(rires)"])
    }

    @Test func aWordWithoutTimesFollowsTheOneBefore() {
        var assembler = TranscriptAssembler()
        assembler.apply(micEvent([word("un", 1.0, 1.4), ScribeWord(text: "deux"), word("trois", 1.8, 2.0)], received: 9_000), from: .microphone)
        let next = assembler.apply(micEvent([word("quatre", 3.0, 3.4)], received: 12_000), from: .microphone)
        #expect(assembler.segments.first == TranscriptSegment(source: .microphone, startMs: 1_000, endMs: 2_000, text: "un deux trois"))
        #expect(next.map(\.text) == ["quatre"])
    }

    @Test func segmentsOfBothSourcesAreOrderedInTime() {
        var assembler = TranscriptAssembler()
        assembler.apply(micEvent([word("Moi", 5.0, 5.5)]), from: .microphone)
        assembler.apply(systemEvent(0, [word("Eux", 1.0, 2.0, speaker: "speaker_0")]), from: .system)
        assembler.apply(micEvent([word("Encore", 6.0, 6.5)]), from: .microphone)
        #expect(assembler.segments.map(\.text) == ["Eux", "Moi", "Encore"])
        #expect(assembler.turns().map(\.label) == ["Voix 2", "Moi"])
        #expect(assembler.turns().last?.text == "Moi Encore")
    }

    @Test func audioResentAfterAReconnectDoesNotDuplicateText() {
        var assembler = TranscriptAssembler()
        assembler.apply(micEvent([word("un", 0.0, 0.5), word("deux", 0.6, 1.0)]), from: .microphone)
        assembler.apply(.settled(untilMs: 1_000), from: .microphone)
        assembler.apply(.connectionLost, from: .microphone)
        assembler.apply(.sessionRestarted(offsetMs: 500), from: .microphone)
        // La nouvelle session repart à 500 ms : « deux » est renvoyé, puis vient « trois ».
        let new = assembler.apply(micEvent([word("deux", 0.1, 0.5), word("trois", 0.8, 1.2)], offset: 500), from: .microphone)
        #expect(new.map(\.text) == ["trois"])
        #expect(assembler.gaps.isEmpty)
    }

    @Test func aLongOutageIsRecordedAsAGap() {
        var assembler = TranscriptAssembler()
        assembler.apply(.settled(untilMs: 60_000), from: .system)
        assembler.apply(.connectionLost, from: .system)
        assembler.apply(.sessionRestarted(offsetMs: 95_000), from: .system)
        #expect(assembler.gaps == [TranscriptGap(source: .system, startMs: 60_000, endMs: 95_000)])
    }

    @Test func speakersOfANewSessionAreNotMergedWithTheOldOnes() {
        var assembler = TranscriptAssembler()
        assembler.apply(systemEvent(0, [word("A", 0, 0.5, speaker: "speaker_0"), word("B", 0.6, 1, speaker: "speaker_1")]), from: .system)
        assembler.apply(.sessionRestarted(offsetMs: 2_000), from: .system)
        let new = assembler.apply(systemEvent(0, [word("C", 0, 0.5, speaker: "speaker_0")], offset: 2_000), from: .system)
        #expect(new.first?.speakerIndex == 2)
    }

    @Test func touchingWordsAreNotTakenForDuplicates() {
        var assembler = TranscriptAssembler()
        assembler.apply(micEvent([word("fin", 0.0, 1.0)]), from: .microphone)
        let new = assembler.apply(micEvent([word("suite", 0.95, 1.4)]), from: .microphone)
        #expect(new.map(\.text) == ["suite"])
    }
    // MARK: - Pause

    @Test func aPauseLeavesOnePauseGapPerSourceAndNoConnectionGap() {
        var assembler = TranscriptAssembler()
        assembler.apply(micEvent([word("Avant", 1.0, 1.5)]), from: .microphone)
        let new = assembler.markPause(fromMs: 60_000, toMs: 180_000)
        let expected = [TranscriptGap(source: .microphone, startMs: 60_000, endMs: 180_000, kind: .pause),
                        TranscriptGap(source: .system, startMs: 60_000, endMs: 180_000, kind: .pause)]
        #expect(new == expected)
        #expect(assembler.gaps == expected)
        // Après la reprise, les flux sont replacés à 180 s : le texte suit, sans trou de connexion.
        let after = assembler.apply(micEvent([word("Après", 0.5, 1.0)]).shifted(by: 180_000), from: .microphone)
        #expect(after.map(\.startMs) == [180_500])
        #expect(assembler.gaps == expected)
    }

    // MARK: - Ce qui n'a pas été rendu

    @Test func whatThePausedSessionNeverGaveBackIsAGapUpToThePause() {
        var assembler = TranscriptAssembler()
        assembler.sessionStarts(atMs: 0, from: .system, in: 0)
        assembler.apply(.settled(untilMs: 40_000), from: .system)
        assembler.markPause(fromMs: 60_000, toMs: 90_000)
        assembler.sessionStarts(atMs: 90_000, from: .system, in: 1)
        assembler.apply(.settled(untilMs: 100_000), from: .system)
        assembler.apply(.ended, from: .system)
        assembler.markEnd(atMs: 101_000)
        assembler.markEnd(atMs: 110_000)
        #expect(assembler.gaps.filter { $0.kind == .connection } == [TranscriptGap(source: .system, startMs: 40_000, endMs: 60_000)])
    }

    /// Réseau coupé à la pause, revenu après la reprise : la session d'avant rend ses derniers mots après les premiers de
    /// la suivante.
    @Test func lastWordsBeforeAPauseMayArriveAfterTheNextOnes() {
        var assembler = TranscriptAssembler()
        assembler.sessionStarts(atMs: 0, from: .system, in: 0)
        assembler.apply(systemEvent(0, [word("Un", 1.0, 1.5, speaker: "speaker_0")]), from: .system, in: 0)
        assembler.markPause(fromMs: 10_000, toMs: 20_000)
        assembler.sessionStarts(atMs: 20_000, from: .system, in: 1)
        assembler.apply(systemEvent(0, [word("Trois", 0.5, 1.0, speaker: "speaker_0")]).shifted(by: 20_000), from: .system, in: 1)
        assembler.apply(.sessionRestarted(offsetMs: 0), from: .system, in: 0)
        assembler.apply(systemEvent(1, [word("Un", 1.0, 1.5, speaker: "speaker_0"), word("Deux", 8.0, 8.5, speaker: "speaker_0")]), from: .system, in: 0)
        assembler.apply(.ended, from: .system, in: 0)
        assembler.apply(systemEvent(1, [word("Quatre", 2.0, 2.5, speaker: "speaker_0")]).shifted(by: 20_000), from: .system, in: 1)
        assembler.apply(.ended, from: .system, in: 1)
        assembler.markEnd(atMs: 30_000)
        #expect(assembler.segments.map(\.text) == ["Un", "Deux", "Trois", "Quatre"])
        // « Deux » vient d'une autre session que « Un » : rien ne dit que c'est la même personne.
        #expect(assembler.segments.map(\.speakerIndex) == [0, 2, 1, 1])
        #expect(assembler.gaps.allSatisfy { $0.kind == .pause })
    }

    @Test func aNewVoiceInTheLastWordsDoesNotTakeTheNumberOfTheNextSession() {
        var assembler = TranscriptAssembler()
        assembler.apply(systemEvent(0, [word("Alice", 1.0, 1.5, speaker: "speaker_0")]), from: .system, in: 0)
        assembler.markPause(fromMs: 10_000, toMs: 11_000)
        assembler.apply(systemEvent(1, [word("Bob", 9.0, 9.5, speaker: "speaker_1")]), from: .system, in: 0)
        assembler.apply(systemEvent(0, [word("Carol", 0.5, 1.0, speaker: "speaker_0")]).shifted(by: 11_000), from: .system, in: 1)
        #expect(assembler.segments.map(\.speakerIndex) == [0, 1, 2])
    }

    @Test func aMeetingClosedBeforeItsLastWordsCameSaysWhatIsMissing() {
        var assembler = TranscriptAssembler()
        for source in TranscriptSource.allCases { assembler.sessionStarts(atMs: 0, from: source, in: 0) }
        assembler.apply(.settled(untilMs: 55_000), from: .microphone)
        assembler.apply(.ended, from: .microphone)
        assembler.apply(.settled(untilMs: 52_000), from: .system)
        assembler.markEnd(atMs: 55_000)
        #expect(assembler.gaps == [TranscriptGap(source: .system, startMs: 52_000, endMs: 55_000)])
    }

    @Test func theFirstChunkAFewMillisecondsLateIsNotAGap() {
        var assembler = TranscriptAssembler()
        assembler.sessionStarts(atMs: 7_500, from: .microphone, in: 0)
        assembler.apply(.sessionRestarted(offsetMs: 7_560), from: .microphone)
        #expect(assembler.gaps == [TranscriptGap(source: .microphone, startMs: 0, endMs: 7_500)])
    }

    /// Casque branché puis arrêt : la session d'après n'a pas eu le temps d'être lue.
    @Test func aRestartedCaptureNeverReadIsAGap() {
        var assembler = TranscriptAssembler()
        assembler.sessionStarts(atMs: 0, from: .microphone, in: 0)
        assembler.sessionAwaited(from: .microphone, in: 0)
        assembler.apply(.settled(untilMs: 30_000), from: .microphone)
        assembler.apply(.ended, from: .microphone)
        assembler.markEnd(atMs: 36_000)
        #expect(assembler.gaps == [TranscriptGap(source: .microphone, startMs: 30_000, endMs: 36_000)])
    }

    @Test func aRestartedCaptureLeavesTheTimeWithoutSoundAsAGap() {
        var assembler = TranscriptAssembler()
        assembler.sessionStarts(atMs: 0, from: .microphone, in: 0)
        assembler.sessionAwaited(from: .microphone, in: 0)
        assembler.apply(.settled(untilMs: 30_000), from: .microphone)
        assembler.apply(.ended, from: .microphone)
        assembler.sessionStarts(atMs: 32_000, from: .microphone, in: 0)
        assembler.apply(.settled(untilMs: 40_000), from: .microphone)
        assembler.apply(.ended, from: .microphone)
        assembler.markEnd(atMs: 40_050)
        #expect(assembler.gaps == [TranscriptGap(source: .microphone, startMs: 30_000, endMs: 32_000)])
    }

    // MARK: - Ce qui n'a pas été capté

    /// Casque retiré puis « Arrêter » : la session a tout rendu, mais plus rien n'arrivait.
    @Test(arguments: [(5_300, true), (9_500, false)])
    func aCaptureDownWhenTheSpanEndsIsAGap(lastSoundMs: Int, isGap: Bool) {
        var assembler = TranscriptAssembler()
        assembler.sessionStarts(atMs: 0, from: .microphone, in: 0)
        assembler.apply(.settled(untilMs: 5_300), from: .microphone)
        assembler.captureEnded(atMs: 10_000, lastSoundMs: lastSoundMs, from: .microphone, in: 0)
        assembler.markPause(fromMs: 10_000, toMs: 20_000)
        assembler.apply(.ended, from: .microphone, in: 0)
        assembler.markEnd(atMs: 20_000)
        #expect(assembler.gaps.filter { $0.kind == .connection }
                == (isGap ? [TranscriptGap(source: .microphone, startMs: 5_300, endMs: 10_000)] : []))
    }

    @Test func whatTheSessionOwesAndWhatWasNotHeardMakeOneGap() {
        var assembler = TranscriptAssembler()
        assembler.sessionStarts(atMs: 0, from: .system, in: 0)
        assembler.apply(.settled(untilMs: 4_000), from: .system)
        assembler.captureEnded(atMs: 10_000, lastSoundMs: 6_000, from: .system, in: 0)
        assembler.markEnd(atMs: 10_000)
        #expect(assembler.gaps == [TranscriptGap(source: .system, startMs: 4_000, endMs: 10_000)])
    }

    @Test(arguments: [(31_900, false), (36_000, true)])
    func aCaptureThatStartsLateIsAGapPastTwoSeconds(firstSoundMs: Int, isGap: Bool) {
        var assembler = TranscriptAssembler()
        assembler.markPause(fromMs: 20_000, toMs: 30_000)
        assembler.sessionStarts(atMs: 30_000, from: .system, in: 1)
        assembler.captureStarted(atMs: firstSoundMs, from: .system, in: 1)
        assembler.captureStarted(atMs: firstSoundMs, from: .system, in: 1)
        assembler.apply(.ended, from: .system, in: 1)
        assembler.markEnd(atMs: 60_000)
        #expect(assembler.gaps.filter { $0.kind == .connection }
                == (isGap ? [TranscriptGap(source: .system, startMs: 30_000, endMs: firstSoundMs)] : []))
    }

    @Test(arguments: [(1_900, false), (12_000, true)])
    func aCaptureThatGaveNothingIsAGapPastTwoSeconds(endMs: Int, isGap: Bool) {
        var assembler = TranscriptAssembler()
        assembler.sessionStarts(atMs: 0, from: .system, in: 0)
        assembler.captureEnded(atMs: endMs, lastSoundMs: nil, from: .system, in: 0)
        assembler.apply(.ended, from: .system, in: 0)
        assembler.markEnd(atMs: endMs)
        #expect(assembler.gaps == (isGap ? [TranscriptGap(source: .system, startMs: 0, endMs: endMs)] : []))
    }

    @Test func speakersAfterAPauseAreNumberedApart() {
        var assembler = TranscriptAssembler()
        assembler.apply(systemEvent(0, [word("Avant", 1.0, 1.5, speaker: "speaker_0")]), from: .system)
        assembler.markPause(fromMs: 10_000, toMs: 20_000)
        let after = assembler.apply(systemEvent(0, [word("Après", 0.5, 1.0, speaker: "speaker_0")]).shifted(by: 20_000), from: .system)
        #expect(after.map(\.speakerIndex) == [1])
    }

    @Test func shiftingMovesEveryPosition() {
        #expect(TranscriberOutput.settled(untilMs: 5).shifted(by: 100) == .settled(untilMs: 105))
        #expect(TranscriberOutput.ended.shifted(by: 100) == .ended)
        #expect(TranscriberOutput.sessionRestarted(offsetMs: 5).shifted(by: 100) == .sessionRestarted(offsetMs: 105))
        #expect(TranscriberOutput.event(.sessionStarted, sessionOffsetMs: 1, receivedAtMs: 2).shifted(by: 100)
                == .event(.sessionStarted, sessionOffsetMs: 101, receivedAtMs: 102))
    }
}
