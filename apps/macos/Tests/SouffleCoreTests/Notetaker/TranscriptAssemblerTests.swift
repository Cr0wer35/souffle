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
        .event(.diarized(segmentIndex: index, words: words), sessionOffsetMs: offset, receivedAtMs: received)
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
        assembler.apply(.connectionLost(atMs: 1_200), from: .microphone)
        assembler.apply(.sessionRestarted(offsetMs: 500), from: .microphone)
        // La nouvelle session repart à 500 ms : « deux » est renvoyé, puis vient « trois ».
        let new = assembler.apply(micEvent([word("deux", 0.1, 0.5), word("trois", 0.8, 1.2)], offset: 500), from: .microphone)
        #expect(new.map(\.text) == ["trois"])
        #expect(assembler.gaps.isEmpty)
    }

    @Test func aLongOutageIsRecordedAsAGap() {
        var assembler = TranscriptAssembler()
        assembler.apply(.connectionLost(atMs: 60_000), from: .system)
        assembler.apply(.connectionLost(atMs: 61_000), from: .system)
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

    @Test func aConnectionLostBeforeThePauseEndsWhereThePauseStarts() {
        var assembler = TranscriptAssembler()
        assembler.apply(.connectionLost(atMs: 40_000), from: .system)
        let new = assembler.markPause(fromMs: 60_000, toMs: 90_000)
        #expect(new.contains(TranscriptGap(source: .system, startMs: 40_000, endMs: 60_000, kind: .connection)))
        #expect(new.filter { $0.kind == .pause }.count == 2)
    }

    /// Réseau coupé à la pause, revenu après la reprise : la session d'avant rend ses derniers mots après les premiers de
    /// la suivante.
    @Test func lastWordsBeforeAPauseMayArriveAfterTheNextOnes() {
        var assembler = TranscriptAssembler()
        assembler.apply(systemEvent(0, [word("Un", 1.0, 1.5, speaker: "speaker_0")]), from: .system)
        assembler.markPause(fromMs: 10_000, toMs: 20_000)
        assembler.apply(systemEvent(0, [word("Trois", 0.5, 1.0, speaker: "speaker_0")]).shifted(by: 20_000), from: .system)
        assembler.apply(.sessionRestarted(offsetMs: 0), from: .system)
        assembler.apply(systemEvent(1, [word("Un", 1.0, 1.5, speaker: "speaker_0"), word("Deux", 8.0, 8.5, speaker: "speaker_0")]), from: .system)
        assembler.apply(systemEvent(1, [word("Quatre", 2.0, 2.5, speaker: "speaker_0")]).shifted(by: 20_000), from: .system)
        #expect(assembler.segments.map(\.text) == ["Un", "Deux", "Trois", "Quatre"])
        #expect(assembler.segments.map(\.speakerIndex) == [0, 0, 1, 1])
    }

    @Test func aConnectionNeverRestoredIsAGapUntilTheEnd() {
        var assembler = TranscriptAssembler()
        assembler.apply(.connectionLost(atMs: 40_000), from: .system)
        assembler.markEnd(atMs: 55_000)
        assembler.markEnd(atMs: 60_000)
        #expect(assembler.gaps == [TranscriptGap(source: .system, startMs: 40_000, endMs: 55_000)])
    }

    @Test func speakersAfterAPauseAreNumberedApart() {
        var assembler = TranscriptAssembler()
        assembler.apply(systemEvent(0, [word("Avant", 1.0, 1.5, speaker: "speaker_0")]), from: .system)
        assembler.markPause(fromMs: 10_000, toMs: 20_000)
        let after = assembler.apply(systemEvent(0, [word("Après", 0.5, 1.0, speaker: "speaker_0")]).shifted(by: 20_000), from: .system)
        #expect(after.map(\.speakerIndex) == [1])
    }

    @Test func shiftingMovesEveryPosition() {
        #expect(TranscriberOutput.connectionLost(atMs: 5).shifted(by: 100) == .connectionLost(atMs: 105))
        #expect(TranscriberOutput.sessionRestarted(offsetMs: 5).shifted(by: 100) == .sessionRestarted(offsetMs: 105))
        #expect(TranscriberOutput.event(.sessionStarted, sessionOffsetMs: 1, receivedAtMs: 2).shifted(by: 100)
                == .event(.sessionStarted, sessionOffsetMs: 101, receivedAtMs: 102))
    }
}
