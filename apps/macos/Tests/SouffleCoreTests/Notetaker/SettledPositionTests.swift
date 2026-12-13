import Testing
import SouffleCore

@Suite("SettledPosition")
struct SettledPositionTests {
    private func dated(_ words: (String, Double, Double)...) -> ScribeEvent {
        .committedWithTimestamps(text: "", words: words.map { ScribeWord(text: $0.0, startSeconds: $0.1, endSeconds: $0.2) })
    }

    @Test("Nothing is settled by being sent or received: it takes 4 quiet seconds after the server has it, and what follows it")
    func silence() {
        var position = SettledPosition(written: .timestamped)
        position.opened(atMs: 0)
        position.received(untilMs: 10_000, at: 10)
        position.received(untilMs: 12_000, at: 13.9)
        #expect(position.ms == 0)
        position.received(untilMs: 14_000, at: 14)
        #expect(position.ms == 8_000)
        position.received(untilMs: 15_000, at: 18)
        #expect(position.ms == 12_000)
    }

    @Test("A sentence being said holds everything from before its first word, until its dated words")
    func pendingSentence() {
        var position = SettledPosition(written: .timestamped)
        position.opened(atMs: 0)
        position.received(untilMs: 10_000, at: 10)
        position.received(untilMs: 14_000, at: 14)
        position.apply(.partial(text: "Bon"), from: 0, at: 14.5)
        position.received(untilMs: 30_000, at: 30)
        position.received(untilMs: 40_000, at: 40)
        #expect(position.ms == 8_000)
        position.apply(.committed(text: "Bonjour à tous.", segmentIndex: nil), from: 0, at: 40.1)
        #expect(position.ms == 8_000) // seuls les mots datés sont écrits
        position.apply(dated(("Bonjour", 13, 13.5), ("tous.", 38, 39)), from: 0, at: 40.2)
        #expect(position.ms == 39_000)
    }

    /// 20 s renvoyées et reçues d'un coup : le serveur n'en a transcrit que le début quand la connexion tombe.
    @Test("What is received is not what is transcribed: a replay is settled word by word")
    func replay() {
        var position = SettledPosition(written: .timestamped)
        position.opened(atMs: 40_000)
        position.received(untilMs: 60_000, at: 61)
        position.apply(dated(("un", 0, 3)), from: 40_000, at: 62)
        position.received(untilMs: 61_000, at: 65)
        #expect(position.ms == 43_000)
    }

    @Test("A connection that falls before its dated words leaves what was settled before, not less, not more")
    func reconnection() {
        var position = SettledPosition(written: .timestamped)
        position.opened(atMs: 0)
        position.apply(dated(("un", 5, 8)), from: 0, at: 9)
        position.apply(.partial(text: "deux"), from: 0, at: 10)
        position.opened(atMs: 2_000)
        #expect(position.ms == 8_000)
        position.opened(atMs: 12_000) // les 20 s gardées ne remontent plus assez loin : c'est un trou
        #expect(position.ms == 12_000)
    }

    /// Le son du Mac reçoit aussi les mots datés sans locuteur, juste avant ceux que l'on écrit.
    @Test("Only the message that writes the words of this stream settles them")
    func otherKind() {
        var position = SettledPosition(written: .diarized)
        position.opened(atMs: 0)
        position.apply(.partial(text: "un"), from: 0, at: 1)
        position.apply(dated(("un", 1, 2)), from: 0, at: 3)
        position.received(untilMs: 5_000, at: 3)
        position.received(untilMs: 9_000, at: 9)
        #expect(position.ms == 0)
        position.apply(.diarized(segmentIndex: 0, text: "un", words: [ScribeWord(text: "un", startSeconds: 1, endSeconds: 2)]), from: 0, at: 9.1)
        #expect(position.ms == 2_000)
    }

    /// Deux coupures à une demi-heure d'écart pendant que l'on écoute : la seconde ne perd pas la demi-heure.
    @Test("Once heard again and quiet, what the previous connection left is settled")
    func listener() {
        var position = SettledPosition(written: .timestamped)
        position.opened(atMs: 0)
        position.apply(.partial(text: "hum"), from: 0, at: 20)
        position.opened(atMs: 5_000)
        position.received(untilMs: 25_000, at: 26)
        position.received(untilMs: 29_000, at: 30)
        #expect(position.ms == 23_000)
    }

    /// Arrêt pendant que la phrase d'avant est en train d'être datée : la dernière n'est pas encore écrite.
    @Test("Dated words do not settle the sentence that began after theirs was committed")
    func nextSentence() {
        var position = SettledPosition(written: .timestamped)
        position.opened(atMs: 0)
        position.apply(.partial(text: "un"), from: 0, at: 1)
        position.apply(.committed(text: "un", segmentIndex: nil), from: 0, at: 3)
        position.received(untilMs: 5_000, isFinal: true, at: 5)
        position.apply(.partial(text: "deux"), from: 0, at: 5.1)
        position.apply(dated(("un", 1, 2)), from: 0, at: 5.2)
        position.received(untilMs: 5_000, isFinal: true, at: 10)
        #expect(!position.isSettled(endMs: 5_000))
        position.apply(.committed(text: "deux", segmentIndex: nil), from: 0, at: 10.1)
        position.received(untilMs: 5_000, isFinal: true, at: 15)
        #expect(position.ms == 2_000)
        position.apply(dated(("deux", 4, 4.8)), from: 0, at: 15.1)
        #expect(position.ms == 4_800)
        position.received(untilMs: 5_000, isFinal: true, at: 19.2)
        #expect(position.isSettled(endMs: 5_000))
    }

    /// Un commit sans rien dedans a ses mots datés, vides eux aussi : ils ne répondent pas à la phrase d'avant.
    @Test("An empty commit, and its empty answer, prove nothing")
    func emptyCommit() {
        var position = SettledPosition(written: .diarized)
        position.opened(atMs: 0)
        position.apply(.partial(text: "un"), from: 0, at: 1)
        position.apply(.committed(text: "un", segmentIndex: 0), from: 0, at: 2)
        position.received(untilMs: 3_000, isFinal: true, at: 3)
        position.apply(.committed(text: "", segmentIndex: 1), from: 0, at: 3.1)
        position.apply(.diarized(segmentIndex: 1, text: "", words: []), from: 0, at: 3.2)
        position.received(untilMs: 3_000, isFinal: true, at: 9)
        #expect(position.ms == 0)
    }

    /// Un rire, par exemple : le texte est écrit, aucun mot n'est daté.
    @Test("An answer whose text has no dated word still answers its commit", arguments: [CommitKind.timestamped, .diarized])
    func textWithoutWords(written: CommitKind) {
        var position = SettledPosition(written: written)
        position.opened(atMs: 0)
        position.apply(.partial(text: "(rires)"), from: 0, at: 1)
        position.apply(.committed(text: "(rires)", segmentIndex: 0), from: 0, at: 2)
        position.received(untilMs: 3_000, isFinal: true, at: 3)
        position.apply(written == .diarized ? .diarized(segmentIndex: 0, text: "(rires)", words: [])
                                            : .committedWithTimestamps(text: "(rires)", words: []), from: 0, at: 3.1)
        position.received(untilMs: 3_000, isFinal: true, at: 8)
        #expect(position.ms == 3_000)
    }

    @Test("A partial text taken back no longer holds anything")
    func takenBack() {
        var position = SettledPosition(written: .timestamped)
        position.opened(atMs: 0)
        position.received(untilMs: 10_000, at: 10)
        position.received(untilMs: 20_000, at: 20)
        position.apply(.partial(text: "hum"), from: 0, at: 20)
        position.apply(.partial(text: ""), from: 0, at: 21)
        position.received(untilMs: 40_000, at: 40)
        #expect(position.ms == 18_000)
        // Renvoyé de temps en temps, un texte vide n'est pas un texte.
        position.apply(.partial(text: ""), from: 0, at: 43)
        position.received(untilMs: 44_000, at: 44)
        #expect(position.ms == 38_000)
    }

    /// ElevenLabs traite l'audio par morceaux, et n'entend la fin qu'avec la suite ou un commit : casque retiré au milieu
    /// d'un mot, son silence ne dit rien de ce mot.
    @Test("Quiet proves nothing for the last two seconds received, until the final commit is")
    func heldByTheServer() {
        var position = SettledPosition(written: .timestamped)
        position.opened(atMs: 0)
        position.received(untilMs: 10_000, at: 10)
        position.received(untilMs: 10_000, at: 60)
        #expect(position.ms == 8_000)
        position.received(untilMs: 10_000, isFinal: true, at: 61)
        position.received(untilMs: 10_000, isFinal: true, at: 64)
        #expect(!position.isSettled(endMs: 10_000))
        position.received(untilMs: 10_000, isFinal: true, at: 65)
        #expect(position.isSettled(endMs: 10_000))
    }

    @Test("When the audio is over, everything up to its end is settled by one wait")
    func oneWait() {
        var position = SettledPosition(written: .timestamped)
        position.opened(atMs: 0)
        position.received(untilMs: 9_000, at: 9)
        position.received(untilMs: 12_000, isFinal: true, at: 12)
        position.received(untilMs: 12_000, isFinal: true, at: 13.5)
        #expect(position.ms == 7_000)
        position.received(untilMs: 12_000, isFinal: true, at: 16)
        #expect(position.isSettled(endMs: 12_000))
    }
}

@Suite("PongHabit")
struct PongHabitTests {
    @Test("Pings are trusted from the start, and for good after one answer")
    func answered() {
        var habit = PongHabit()
        #expect(habit.isExpected)
        habit.answered()
        habit.silence(openedAt: 0, at: 10)
        habit.silence(openedAt: 11, at: 21)
        habit.spokeWithoutAnswering()
        #expect(habit.isExpected)
    }

    @Test("Two sessions opened one after the other without any answer: this server does not answer pings")
    func neverAnswered() {
        var habit = PongHabit()
        habit.silence(openedAt: 0, at: 10)
        habit.silence(openedAt: 0.2, at: 10.2) // l'autre source, tombée avec le même réseau
        #expect(habit.isExpected)
        habit.silence(openedAt: 12, at: 22)
        #expect(!habit.isExpected)
    }

    @Test("A server that speaks and leaves a ping without answer does not answer pings")
    func speaking() {
        var habit = PongHabit()
        habit.spokeWithoutAnswering()
        #expect(!habit.isExpected)
    }
}

@Suite("RetryPace")
struct RetryPaceTests {
    private func delays(_ count: Int, usesToken: Bool, hurried: Bool = false) -> [Int] {
        var pace = RetryPace()
        return (0..<count).map { _ in pace.next(usesToken: usesToken, hurried: hurried) }
    }

    @Test("Attempts never come without a pause, however many")
    func bounded() {
        #expect(Array(delays(6, usesToken: false).prefix(5)) == [1, 2, 4, 8, 8])
        #expect(delays(200, usesToken: false).suffix(190).allSatisfy { $0 == 8 })
    }

    @Test("Ten minutes of outage use a few tokens of the day, not all of them")
    func tokens() {
        var elapsed = 0
        let tokens = delays(200, usesToken: true).prefix { delay in
            defer { elapsed += delay }
            return elapsed < 600
        }.count
        #expect(tokens < 30)
    }

    /// Une connexion qui tombe toutes les douze secondes : l'attente reste sous les 20 s d'audio gardées, rien ne se perd.
    @Test("A connection that does not hold keeps the attempts spaced, without reaching the long wait")
    func unstable() {
        var pace = RetryPace()
        let delays = (0..<20).map { _ in
            defer { pace.brieflyOpened() }
            return pace.next(usesToken: true, hurried: false)
        }
        #expect(Array(delays.prefix(4)) == [1, 2, 4, 8])
        #expect(delays.dropFirst(3).allSatisfy { $0 == 8 })
    }

    @Test("A stream whose audio is over hurries at first: the next one may be waiting")
    func hurried() {
        #expect(delays(10, usesToken: true, hurried: true) == [1, 1, 1, 1, 1, 1, 1, 1, 30, 30])
    }
}
