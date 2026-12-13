import Testing
import SouffleCore

@Suite("SettledPosition")
struct SettledPositionTests {
    private func dated(_ words: (String, Double, Double)...) -> ScribeEvent {
        .committedWithTimestamps(text: "", words: words.map { ScribeWord(text: $0.0, startSeconds: $0.1, endSeconds: $0.2) })
    }

    @Test("Nothing is settled by being sent or received: it takes 4 quiet seconds after the server has it")
    func silence() {
        var position = SettledPosition(written: .timestamped)
        position.opened(atMs: 0)
        position.received(untilMs: 10_000, at: 10)
        position.received(untilMs: 12_000, at: 13.9)
        #expect(position.ms == 0)
        position.received(untilMs: 14_000, at: 14)
        #expect(position.ms == 10_000)
        position.received(untilMs: 15_000, at: 18)
        #expect(position.ms == 14_000)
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
        #expect(position.ms == 10_000)
        position.apply(.committed(text: "Bonjour à tous.", segmentIndex: nil), from: 0, at: 40.1)
        #expect(position.ms == 10_000) // seuls les mots datés sont écrits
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
        position.apply(.diarized(segmentIndex: 0, words: [ScribeWord(text: "un", startSeconds: 1, endSeconds: 2)]), from: 0, at: 9.1)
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
        #expect(position.ms == 25_000)
    }

    @Test("Dated words that come after all the audio was received are the last ones")
    func lastWords() {
        var position = SettledPosition(written: .timestamped)
        position.opened(atMs: 0)
        position.received(untilMs: 9_000, at: 9)
        position.apply(dated(("un", 5, 8)), from: 0, at: 9.1)
        #expect(!position.hasLastWords(endMs: 10_000))
        position.received(untilMs: 10_000, at: 10)
        #expect(position.hasReceived(endMs: 10_000))
        #expect(!position.hasLastWords(endMs: 10_000))
        position.apply(dated(("deux", 9, 9.8)), from: 0, at: 10.4)
        #expect(position.hasLastWords(endMs: 10_000))
        position.apply(.partial(text: "trois"), from: 0, at: 10.5)
        #expect(!position.hasLastWords(endMs: 10_000))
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

    @Test("A stream whose audio is over hurries at first: the next one may be waiting")
    func hurried() {
        #expect(delays(10, usesToken: true, hurried: true) == [1, 1, 1, 1, 1, 1, 1, 1, 30, 30])
    }
}
