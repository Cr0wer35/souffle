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

    /// Une réunion sur haut-parleurs : assez d'écho, deux minutes avant comme après, pour que le filtre agisse.
    private var onSpeakers: [TranscriptSegment] {
        [other("Bonjour à tous, on va parler du budget et du calendrier de la semaine prochaine.", 0, 5_000),
         me("Bonjour à tous, on va parler du budget et du calendrier de la semaine prochaine.", 100, 5_100)]
            + [other("Le fournisseur a répondu hier soir, il garde le même prix pour toute l'année prochaine et la suivante.", 100_000, 105_000),
               me("Le fournisseur a répondu hier soir, il garde le même prix pour toute l'année prochaine et la suivante.", 100_100, 105_100),
               other("Il reste à choisir la couleur des portes et la taille des fenêtres du salon.", 106_000, 111_000),
               me("Il reste à choisir la couleur des portes et la taille des fenêtres du salon.", 106_100, 111_100)]
    }

    private func mine(_ segments: [TranscriptSegment]) -> [String] {
        EchoFilter.withoutEcho(segments).filter { $0.source == .microphone }.map(\.text)
    }

    @Test("The others' words heard by the microphone go; theirs stay")
    func wholeEcho() {
        let filtered = EchoFilter.withoutEcho(onSpeakers)
        #expect(filtered == onSpeakers.filter { $0.source == .system })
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

    /// Une réponse reprend les mots qu'on vient d'entendre, après eux : l'écho, lui, arrive en même temps.
    @Test("An answer that takes up their words is mine", arguments: [
        ("Il y a un problème avec le devis du client", "Il y a aussi le budget à revoir"),
        ("Oui tout à fait et on lance lundi", "Tout à fait."),
        ("On décale à jeudi quatorze heures", "Jeudi quatorze heures, parfait pour moi."),
        ("On peut livrer vendredi matin sans problème", "On peut livrer lundi matin sans problème"),
        ("Le devis est de quatre mille huit cents euros", "Quatre mille huit cents euros, d'accord."),
        ("Je pense que c'est trop cher pour nous", "Je pense que non, c'est le bon prix."),
    ])
    func answers(said: String, answer: String) {
        let segments = onSpeakers + [other(said, 10_000, 12_500), me(answer, 12_800, 15_000)]
        #expect(mine(segments) == [answer])
    }

    @Test("Three words in common in a sentence of mine, at the same moment, prove nothing")
    func atTheSameMoment() {
        let segments = onSpeakers + [other("Je pense que c'est trop cher pour nous", 10_000, 12_500),
                                     me("Je pense que non, il faut encore attendre", 10_100, 12_600)]
        #expect(mine(segments) == ["Je pense que non, il faut encore attendre"])
    }

    @Test("A short sentence heard whole is an echo")
    func shortSentence() {
        let segments = onSpeakers + [other("On attend Karim", 10_000, 11_000), me("On attend Karim.", 10_300, 11_300)]
        #expect(mine(segments).isEmpty)
    }

    /// Au casque, les autres parlent peu : dire la même chose qu'eux au même moment ne prouve rien à soi seul.
    @Test("With headphones and few words from the others, what I say with them stays", arguments: [
        ("Bonjour à tous", 0), ("On fait comme ça.", 600), ("C'est pas possible ?", 900), ("Bonne journée à tous et à bientôt", 300),
    ])
    func saidTogether(words: String, lateMs: Int) {
        let quiet = [me("Je vous présente le projet, il commence en janvier et il dure six mois.", 2_000, 8_000), other("D'accord", 9_000, 9_500)]
        let together = [other(words, 20_000, 21_000), me(words, 20_000 + lateMs, 21_000 + lateMs)]
        #expect(EchoFilter.withoutEcho(quiet + together) == quiet + together)
        // Deux fois dans la même réunion, pas davantage.
        let again = [other("Au revoir à tous", 400_000, 401_000), me("Au revoir à tous", 400_200, 401_200)]
        #expect(EchoFilter.withoutEcho(quiet + together + again) == quiet + together + again)
    }

    @Test("On speakers, a moment when the others say little is judged on the whole meeting")
    func quietMoment() {
        let segments = onSpeakers + [other("On attend Karim", 900_000, 901_000), me("On attend Karim.", 900_300, 901_300)]
        #expect(mine(segments).isEmpty)
    }

    /// L'heure d'un mot est déduite du début et de la fin du passage : dans un long passage, elle glisse.
    @Test("A certain echo is followed to its end, even when the time of its words drifts")
    func driftingEcho() {
        let talk = "On a reçu les trois devis hier soir et je propose de prendre le deuxième parce que le délai est plus court et le prix reste correct"
        let segments = onSpeakers + [other(talk, 200_000, 210_000),
                                     me(talk + " moi ça me va très bien on peut signer dès demain matin si tout le monde est d'accord avec ce choix", 200_100, 245_000)]
        #expect(mine(segments) == ["moi ça me va très bien on peut signer dès demain matin si tout le monde est d'accord avec ce choix"])
    }

    /// Les haut-parleurs d'abord, le casque ensuite : chaque moment est jugé sur ce qui l'entoure.
    @Test("Once the headphones are on, nothing is taken away any more")
    func headphonesLater() {
        let talk = "Bonjour à tous, on va parler du budget et du calendrier de la semaine prochaine."
        let before = (0..<6).flatMap { [other(talk, $0 * 10_000, $0 * 10_000 + 5_000), me(talk, $0 * 10_000 + 100, $0 * 10_000 + 5_100)] }
        let after = (30..<40).map { other(talk, $0 * 10_000, $0 * 10_000 + 5_000) }
        let same = [other("Le devis part jeudi matin chez le client", 350_500, 353_000), me("Le devis part jeudi matin chez le client", 351_000, 353_500)]
        #expect(mine(before + after + same) == ["Le devis part jeudi matin chez le client"])
    }

    @Test("Nothing to compare, nothing changed")
    func oneSided() {
        #expect(EchoFilter.withoutEcho([]).isEmpty)
        #expect(EchoFilter.withoutEcho([onSpeakers[0]]) == [onSpeakers[0]])
        #expect(EchoFilter.withoutEcho([onSpeakers[1]]) == [onSpeakers[1]])
    }
}
