import Testing
@testable import SouffleCore

@Suite("EchoFilter")
struct EchoFilterTests {
    private func me(_ text: String, _ startMs: Int, _ endMs: Int) -> TranscriptSegment {
        TranscriptSegment(source: .microphone, startMs: startMs, endMs: endMs, text: text)
    }

    private func other(_ text: String, _ startMs: Int, _ endMs: Int) -> TranscriptSegment {
        TranscriptSegment(source: .system, speakerIndex: 0, startMs: startMs, endMs: endMs, text: text)
    }

    /// Une réunion sur haut-parleurs : assez d'écho pour que le filtre agisse.
    private var onSpeakers: [TranscriptSegment] {
        [other("Bonjour à tous, on va parler du budget et du calendrier de la semaine prochaine.", 0, 5_000),
         me("Bonjour à tous, on va parler du budget et du calendrier de la semaine prochaine.", 100, 5_100)]
    }

    private func mine(_ segments: [TranscriptSegment]) -> [String] {
        EchoFilter.withoutEcho(segments).filter { $0.source == .microphone }.map(\.text)
    }

    @Test("The others' words heard by the microphone go; theirs stay")
    func wholeEcho() {
        let filtered = EchoFilter.withoutEcho(onSpeakers)
        #expect(filtered == [onSpeakers[0]])
    }

    @Test("What I say before, after or between two echoes stays")
    func mixedSegment() {
        let segments = onSpeakers + [
            other("Le devis part jeudi matin chez le client. Ensuite on attend sa réponse écrite.", 10_000, 16_000),
            me("Oui je confirme. Le devis part jeudi matin chez le client. D'accord ensuite on attend sa réponse écrite. Je m'en occupe.",
               9_000, 18_000),
        ]
        #expect(mine(segments) == ["Oui je confirme. D'accord Je m'en occupe."])
    }

    @Test("Accents, capitals and punctuation heard otherwise are the same words")
    func spelledDifferently() {
        let segments = onSpeakers + [other("Ça, c’est réglé. L’équipe arrive à 14 h", 10_000, 13_000),
                                     me("ca c'est réglé, l'équipe arrive, à 14 h.", 10_200, 13_200)]
        #expect(mine(segments).isEmpty)
    }

    @Test("A word the microphone heard a little differently goes with its echo")
    func misheard() {
        let segments = onSpeakers + [other("On livre la maquette vendredi avant la réunion du comité", 10_000, 14_000),
                                     me("On livre la maquettes vendredi avant la réunions du comité", 10_100, 14_100)]
        #expect(mine(segments).isEmpty)
    }

    @Test("A short answer said over the others stays")
    func answerOverTheOthers() {
        let segments = onSpeakers + [other("On livre la maquette vendredi avant la réunion du comité", 10_000, 14_000),
                                     me("On livre la maquette parfait avant la réunion du comité", 10_100, 14_100)]
        #expect(mine(segments) == ["parfait"])
    }

    @Test("Repeating what was just said is not an echo: each of their words is taken away once")
    func repeated() {
        let segments = onSpeakers + [
            other("On décale à jeudi quatorze heures", 10_000, 12_000),
            me("On décale à jeudi quatorze heures. Jeudi quatorze heures, parfait.", 10_100, 14_500),
        ]
        #expect(mine(segments) == ["Jeudi quatorze heures, parfait."])
    }

    @Test("With headphones there is no echo: repeating word for word stays")
    func headphones() {
        let segments = [
            other("Bonjour à tous, on va parler du budget et du calendrier de la semaine prochaine.", 0, 5_000),
            me("Très bien, je vous écoute.", 5_500, 7_000),
            other("On décale à jeudi quatorze heures", 10_000, 12_000),
            me("On décale à jeudi quatorze heures", 12_200, 14_000),
        ]
        #expect(EchoFilter.withoutEcho(segments) == segments)
    }

    @Test("The same words much later are mine")
    func farAway() {
        let segments = onSpeakers + [me("on va parler du budget", 60_000, 62_000)]
        #expect(mine(segments) == ["on va parler du budget"])
    }

    @Test("One or two words in common prove nothing")
    func shortWords() {
        let segments = onSpeakers + [other("Oui, d'accord", 10_000, 11_000), me("Oui, d'accord", 10_100, 11_100)]
        #expect(mine(segments) == ["Oui, d'accord"])
    }

    @Test("Nothing to compare, nothing changed")
    func oneSided() {
        #expect(EchoFilter.withoutEcho([]).isEmpty)
        #expect(EchoFilter.withoutEcho([onSpeakers[0]]) == [onSpeakers[0]])
        #expect(EchoFilter.withoutEcho([onSpeakers[1]]) == [onSpeakers[1]])
    }
}
