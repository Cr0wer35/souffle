import Foundation
import SouffleCore
import SouffleStorage
import SQLite3

/// Une réunion du banc : le vrai enregistreur de l'app, et de quoi attendre.
@MainActor
final class Bench {
    let store: SQLiteMeetingStore
    let recorder: MeetingRecorder
    private(set) var startUptime = 0.0
    /// Ce que les pannes jouées au hasard peuvent coûter au plus (`soak`).
    var mayLose = 0.0
    /// Les notes que le compte rendu de chaque réunion doit lire au moment où il est demandé.
    private var typedNotes: [UUID: String] = [:]
    private var notesWhenAsked: [UUID: String] = [:]
    /// Les notes relues du disque, une fois qu'il les a acceptées.
    private var notesKept: [UUID: String] = [:]
    /// Ce que l'app fait des notes que l'enregistreur n'a pas pu écrire.
    private let drafts: UserNoteDrafts
    private let databaseURL: URL
    private var closingSeconds = 0.0
    private var broken: [String] = []
    private var reconnections = 0
    private let began = ContinuousClock.now

    init(store: SQLiteMeetingStore, databaseURL: URL) {
        self.store = store
        self.databaseURL = databaseURL
        drafts = UserNoteDrafts { try await store.saveUserNotes($0, for: $1) }
        var asked: (UUID) -> Void = { _ in }
        recorder = MeetingRecorder(makeStore: { store }, makeTranscriber: {
            ScribeLiveSession(connector: ScribeConnector(access: .souffle(session: "bench")), languageCode: "fr", keyterms: [])
        }, keepNotes: { [drafts] in drafts.type($0, for: $1) }, requestNotes: { asked($0) }, closed: {})
        asked = { [weak self, drafts] id in
            // Comme `MeetingNotesWriter` : les notes montrées, même refusées par le disque.
            Task { self?.notesWhenAsked[id] = (try? await store.load(id)).map(drafts.text(of:)) }
        }
        Task {
            var last = recorder.status
            while true {
                if recorder.status != last {
                    last = recorder.status
                    if last == .reconnecting { reconnections += 1 }
                    say("\(last)")
                }
                try await Task.sleep(for: .milliseconds(10))
            }
        }
    }

    func say(_ text: String) {
        print(String(format: "%6.1f s  ", Double((ContinuousClock.now - began) / .milliseconds(1)) / 1000) + text)
    }

    func start() async {
        startUptime = RecordingClock.now
        recorder.start(platform: .meet)
        while recorder.status != .recording { await wait(0.01) }
    }

    /// Tape une ligne dans les notes de la réunion en cours.
    func type(_ line: String) {
        guard let call = recorder.call else { return say("no meeting to write in") }
        call.notes += line + "\n"
        typedNotes[call.id] = call.notes
    }

    /// Le disque refuse les notes de l'utilisateur, et elles seules.
    func refuseNotes(_ refused: Bool) {
        var database: OpaquePointer?
        sqlite3_open(databaseURL.path, &database)
        sqlite3_busy_timeout(database, 2_000)
        let sql = refused ? "CREATE TRIGGER refused BEFORE UPDATE OF user_notes ON meetings BEGIN SELECT RAISE(ABORT, 'bench'); END"
            : "DROP TRIGGER refused"
        if sqlite3_exec(database, sql, nil, nil, nil) != SQLITE_OK { say("trigger not changed") }
        sqlite3_close(database)
    }

    /// Le disque accepte de nouveau : les notes gardées sont écrites.
    func writeKeptNotes() async {
        await drafts.flush()
        for id in typedNotes.keys { notesKept[id] = try? await store.load(id)?.userNotes }
    }

    private var notesProblems: [String] {
        typedNotes.compactMap { id, typed in
            switch notesWhenAsked[id] {
            case typed: nil
            case nil: "the notes of a meeting were never asked for"
            case let found?: "notes: \(found.count) characters for the report, \(typed.count) typed"
            }
        } + notesKept.compactMap { id, kept in
            kept == typedNotes[id] ? nil : "notes: \(kept.count) characters kept on disk, \(typedNotes[id]?.count ?? 0) typed"
        }
    }

    func expect(_ holds: Bool, _ what: String) { if !holds { broken.append("not true: \(what)") } }

    func until(_ what: String, within seconds: Double, _ holds: () -> Bool) async {
        let began = ContinuousClock.now
        while !holds(), ContinuousClock.now - began < .seconds(seconds) { await wait(0.05) }
        expect(holds(), what)
    }

    func wait(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }

    func stop() async {
        let stopped = ContinuousClock.now
        recorder.stop()
        await closed()
        closingSeconds = (ContinuousClock.now - stopped) / .seconds(1)
    }

    func closed() async { while !recorder.meetingsInProgress.isEmpty { await wait(0.05) } }

    func verdict(_ expected: Verdict.Expectation) async throws -> Verdict {
        var expected = expected
        expected.lostAtMost += mayLose
        let heard = FakeMac.shared.heard
        if expected.onlyNotes {
            await wait(0.5)
            return Verdict(problems: notesProblems, summary: "\(typedNotes.count) meetings with notes")
        }
        guard let id = try await store.list().first?.id, let record = try await store.load(id) else {
            return Verdict(problems: ["no meeting on disk"])
        }
        var verdict = Verdict.of(record, heard: heard, startUptime: startUptime, expecting: expected)
        await wait(0.5)
        verdict.problems += notesProblems + broken
        // Ce que le réseau a empêché de déclarer part au lancement suivant.
        await SouffleServer.transcriptionTokens.reportPending(session: "bench")
        let left = SouffleServer.fake.unreported
        if left > 0 { verdict.problems.append("\(left) tokens never reported") }
        let minted = SouffleServer.fake.minted
        if minted > expected.tokensAtMost { verdict.problems.append("\(minted) tokens used, at most \(expected.tokensAtMost) expected") }
        if reconnections > expected.reconnectionsAtMost { verdict.problems.append("« Reconnexion » shown \(reconnections) times") }
        if closingSeconds > expected.closesWithin { verdict.problems.append(String(format: "closed in %.1f s", closingSeconds)) }
        verdict.summary += "\(minted) tokens" + String(format: ", closed in %.1f s", closingSeconds)
        return verdict
    }
}

struct Scenario {
    let name: String
    var expected = Verdict.Expectation()
    let play: @MainActor (Bench) async -> Void

    private static let both: Set<TranscriptSource> = [.microphone, .system]

    static let all: [Scenario] = [
        Scenario(name: "plain") { b in
            await b.start(); await b.wait(20); await b.stop()
        },
        // Des réglages illisibles le resteraient : la réunion s'arrête au lieu de vider la journée, et chaque jeton est rendu.
        Scenario(name: "bad-settings", expected: .init(status: .interrupted, lostAtMost: 5, tokensAtMost: 4)) { b in
            await b.start(); await b.wait(8)
            SouffleServer.fake.givesUnreadableSettings.withLock { $0 = true }
            FakeScribe.shared.cut(); await b.wait(12); await b.stop()
            SouffleServer.fake.givesUnreadableSettings.withLock { $0 = false }
        },
        // La dernière ligne, tapée juste avant l'arrêt, est sur disque quand le compte rendu est demandé ; le disque la refuse
        // d'abord.
        Scenario(name: "notes") { b in
            await b.start(); await b.wait(3); b.type("devis"); await b.wait(8)
            b.refuseNotes(true); b.type("dernière ligne"); b.recorder.stop()
            await b.wait(0.2); b.refuseNotes(false); await b.closed()
        },
        // Le disque refuse les notes jusqu'après la fin : elles sont gardées, et écrites dès qu'il accepte.
        Scenario(name: "notes-refused") { b in
            await b.start(); await b.wait(3); b.type("devis"); await b.wait(8)
            b.refuseNotes(true); b.type("dernière ligne"); await b.stop()
            b.refuseNotes(false); await b.writeKeptNotes()
        },
        // Une réunion commence pendant que la précédente se ferme : chacune garde ses notes.
        Scenario(name: "notes-of-two", expected: .init(onlyNotes: true)) { b in
            await b.start(); await b.wait(7); b.type("première"); b.recorder.stop()
            await b.start(); b.type("seconde"); await b.wait(7); b.type("suite"); await b.stop()
        },
        Scenario(name: "cut-twice") { b in
            await b.start(); await b.wait(8); FakeScribe.shared.cut(); await b.wait(6); FakeScribe.shared.cut(); await b.wait(8); await b.stop()
        },
        Scenario(name: "no-network-7s", expected: .init(lostAtMost: 1)) { b in
            await b.start(); await b.wait(8); await FakeScribe.shared.refuse(for: 7); await b.wait(12); await b.stop()
        },
        Scenario(name: "no-network-60s", expected: .init(lostAtMost: 50)) { b in
            await b.start(); await b.wait(8); await FakeScribe.shared.refuse(for: 60); await b.wait(25); await b.stop()
        },
        Scenario(name: "freeze", expected: .init(lostAtMost: 15)) { b in
            await b.start(); await b.wait(8); await FakeScribe.shared.freeze(for: 20); await b.wait(25); await b.stop()
        },
        Scenario(name: "pause") { b in
            await b.start(); await b.wait(7); b.recorder.pause(); await b.wait(6); b.recorder.resume(); await b.wait(8); await b.stop()
        },
        Scenario(name: "pause-quick") { b in
            await b.start(); await b.wait(7)
            for _ in 0..<2 { b.recorder.pause(); await b.wait(0.5); b.recorder.resume(); await b.wait(1.5) }
            await b.wait(10); await b.stop()
        },
        // Cinq pauses en dix secondes, chacune dans un silence : le serveur n'ouvre qu'un jeton de réunion à la fois, une des
        // plages finit parfois seulement à l'arrêt. Tous les mots sont là, avec au plus un faux trou de moins d'une seconde.
        Scenario(name: "pause-quiet", expected: .init(gaps: 0...1)) { b in
            await b.start(); await b.wait(8)
            for _ in 0..<5 {
                FakeMac.shared.silence(both); await b.wait(0.6); b.recorder.pause(); await b.wait(0.4)
                FakeMac.shared.silence([]); b.recorder.resume(); await b.wait(1.5)
            }
            await b.wait(40); await b.stop()
        },
        Scenario(name: "headphones") { b in
            await b.start(); await b.wait(7)
            for _ in 0..<2 { await FakeMac.shared.unplug(both, for: 1.5); await b.wait(1.6) }
            await b.wait(12); await b.stop()
        },
        Scenario(name: "headphones-pause") { b in
            await b.start(); await b.wait(7)
            await FakeMac.shared.unplug(both, for: 1.5); await b.wait(1.2)
            b.recorder.pause(); await b.wait(0.5); b.recorder.resume(); await b.wait(12); await b.stop()
        },
        Scenario(name: "stop-offline", expected: .init(lostAtMost: 8)) { b in
            await b.start(); await b.wait(8)
            async let outage: Void = FakeScribe.shared.refuse(for: 20)
            await b.wait(3); await b.stop(); await outage
        },
        Scenario(name: "pause-offline") { b in
            await b.start(); await b.wait(8)
            async let outage: Void = FakeScribe.shared.refuse(for: 5)
            await b.wait(3); b.recorder.pause(); await outage; await b.wait(2); b.recorder.resume(); await b.wait(8); await b.stop()
        },
        // Un jeton épuisé n'est pas une panne : rien ne se perd, et l'app n'en dit rien.
        Scenario(name: "token-used-up", expected: .init(lostAtMost: 0, reconnectionsAtMost: 0)) { b in
            FakeScribe.shared.limitSockets(to: 9)
            await b.start(); await b.wait(26); await b.stop()
        },
        // Souffle ne s'accorde que 2 s : ce qui n'est pas arrivé est un trou, jamais un silence.
        Scenario(name: "quit", expected: .init(lostAtMost: 4)) { b in
            await b.start(); await b.wait(10); await b.recorder.closeForQuit()
        },
        Scenario(name: "freeze-stop", expected: .init(lostAtMost: 11)) { b in
            await b.start(); await b.wait(8)
            async let outage: Void = FakeScribe.shared.freeze(for: 25)
            await b.wait(6); await b.stop(); await outage
        },
        Scenario(name: "freeze-pause") { b in
            await b.start(); await b.wait(8)
            async let outage: Void = FakeScribe.shared.freeze(for: 10)
            await b.wait(6); b.recorder.pause(); await outage; b.recorder.resume(); await b.wait(25); await b.stop()
        },
        Scenario(name: "freeze-at-open") { b in
            await b.start(); await b.wait(1.5); await FakeScribe.shared.freeze(for: 10); await b.wait(25); await b.stop()
        },
        Scenario(name: "cut-after-stop") { b in
            await b.start(); await b.wait(10); b.recorder.stop(); await b.wait(0.1); FakeScribe.shared.cut(); await b.closed()
        },
        Scenario(name: "cut-after-pause") { b in
            await b.start(); await b.wait(10); b.recorder.pause(); await b.wait(0.1); FakeScribe.shared.cut()
            await b.wait(1); b.recorder.resume(); await b.wait(15); await b.stop()
        },
        // Deux coupures pendant que l'on écoute : la seconde ne fait pas croire perdu tout ce qui les sépare.
        Scenario(name: "listener", expected: .init(lostAtMost: 18, silentGapsAtMost: 28)) { b in
            FakeMac.shared.silence([.microphone])
            await b.start(); await b.wait(8); FakeScribe.shared.cut(); await b.wait(40)
            await FakeScribe.shared.refuse(for: 25); await b.wait(20); await b.stop()
        },
        // Sans réponse aux pings, Souffle cesse vite d'y croire : ni mot perdu, ni réouverture sans fin.
        Scenario(name: "no-pong", expected: .init(tokensAtMost: 10)) { b in
            FakeScribe.shared.answersPings = false
            FakeMac.shared.silence([.microphone])
            await b.start(); await b.wait(45); FakeScribe.shared.cut(); await b.wait(12); await b.stop()
        },
        Scenario(name: "no-pong-short") { b in
            FakeScribe.shared.answersPings = false
            await b.start(); await b.wait(6); await b.stop()
        },
        Scenario(name: "asleep", expected: .init(gaps: 600...604)) { b in
            await b.start(); await b.wait(8); await FakeMac.shared.sleep(for: 600); await b.wait(10); await b.stop()
        },
        // Les AirPods retirés juste avant l'arrêt, ou pas encore prêts au début : ce qui n'a pas été capté est dit.
        Scenario(name: "capture-down-at-stop", expected: .init(gaps: 2.5...4)) { b in
            await b.start(); await b.wait(8)
            async let hole: Void = FakeMac.shared.unplug(both, for: 12)
            await b.wait(3.2); await b.stop(); await hole
        },
        Scenario(name: "capture-down-at-pause", expected: .init(gaps: 2.5...4)) { b in
            await b.start(); await b.wait(8)
            async let hole: Void = FakeMac.shared.unplug(both, for: 5)
            await b.wait(3.2); b.recorder.pause(); await hole; b.recorder.resume(); await b.wait(8); await b.stop()
        },
        // Une capture muette n'a pas besoin de connexion : ni réouverture en boucle, ni « Reconnexion ».
        Scenario(name: "capture-down-50s", expected: .init(gaps: 49...52, tokensAtMost: 6)) { b in
            await b.start(); await b.wait(8); await FakeMac.shared.unplug(both, for: 50); await b.wait(8); await b.stop()
        },
        // Réunion oubliée : la question vient, puis l'arrêt, et le compte rendu est demandé avec les notes.
        Scenario(name: "quiet") { b in
            b.recorder.silenceTiming = .init(askAfter: 6, answerWithin: 4)
            await b.start(); b.type("devis"); await b.wait(8)
            b.expect(b.recorder.endQuestion == nil, "no question while people speak")
            FakeMac.shared.silence(both)
            await b.until("asked, with a stop announced", within: 12) { b.recorder.endQuestion?.stopsAlone == true }
            await b.until("stopped alone", within: 8) { b.recorder.status != .recording }
            await b.closed()
        },
        // On reparle, on prend des notes, on clique sur « Continuer » : la question part et la réunion continue.
        Scenario(name: "quiet-answered") { b in
            b.recorder.silenceTiming = .init(askAfter: 5, answerWithin: 8)
            await b.start(); await b.wait(7); FakeMac.shared.silence(both)
            await b.until("asked", within: 12) { b.recorder.endQuestion != nil }
            FakeMac.shared.silence([])
            await b.until("a word takes it away", within: 5) { b.recorder.endQuestion == nil }
            FakeMac.shared.silence(both)
            await b.until("asked again", within: 12) { b.recorder.endQuestion != nil }
            b.type("devis")
            await b.until("a note takes it away", within: 3) { b.recorder.endQuestion == nil }
            await b.until("asked a third time", within: 8) { b.recorder.endQuestion != nil }
            b.recorder.keepRecording(); await b.wait(12)
            b.expect(b.recorder.endQuestion == nil && b.recorder.status == .recording, "« Continuer » leaves it alone")
            await b.stop()
        },
        // Capot fermé pendant que la question attend : au réveil, la réunion continue.
        Scenario(name: "quiet-asleep", expected: .init(gaps: 600...604)) { b in
            b.recorder.silenceTiming = .init(askAfter: 5, answerWithin: 20)
            await b.start(); await b.wait(7); FakeMac.shared.silence(both)
            await b.until("asked", within: 12) { b.recorder.endQuestion != nil }
            FakeMac.shared.silence([])
            await FakeMac.shared.sleep(for: 600); await b.wait(10)
            b.expect(b.recorder.status == .recording, "still recording after the lid opens"); await b.stop()
        },
        // Un appel reconnu dure encore : la question, jamais l'arrêt.
        Scenario(name: "quiet-in-call") { b in
            b.recorder.silenceTiming = .init(askAfter: 5, answerWithin: 3)
            b.recorder.isInCall = { true }
            await b.start(); await b.wait(7); FakeMac.shared.silence(both)
            await b.until("asked, no stop announced", within: 12) { b.recorder.endQuestion?.stopsAlone == false }
            await b.wait(8); b.expect(b.recorder.status == .recording, "still recording"); await b.stop()
        },
        Scenario(name: "capture-late", expected: .init(gaps: 5...7)) { b in
            async let hole: Void = FakeMac.shared.unplug(both, for: 6)
            await b.wait(0.1); await b.start(); await hole; await b.wait(8); await b.stop()
        },
    ]

    /// Les mêmes arrêts, à des instants qui se suivent de près : l'instant compte.
    static let moments = captureDowns + cutsAfterStop + cutsAfterOutage + silentStops + oneSidedStops

    /// Le son s'arrête au milieu d'une phrase : le serveur en garde la fin jusqu'au commit.
    private static let captureDowns = (0..<20).map { step in
        Scenario(name: "capture-down-\(step)", expected: .init(gaps: 5.5...7)) { b in
            await b.start(); await b.wait(7 + 0.16 * Double(step)); await FakeMac.shared.unplug(both, for: 6); await b.wait(8); await b.stop()
        }
    }

    /// Une phrase d'avant est parfois encore en train d'être datée quand la connexion tombe : l'instant compte.
    private static let cutsAfterStop = (0..<10).map { step in
        Scenario(name: "cut-after-stop-\(step)") { b in
            FakeScribe.shared.datedAfter = 0.9
            await b.start(); await b.wait(9 + 0.31 * Double(step)); b.recorder.stop(); await b.wait(0.5); FakeScribe.shared.cut(); await b.closed()
        }
    }

    /// Arrêt pendant une panne, puis la connexion retombe pendant que le serveur date ce qui lui est renvoyé. Ce qui
    /// n'a pas le temps d'arriver est un trou.
    private static let cutsAfterOutage = (0..<6).map { step in
        Scenario(name: "cut-after-outage-\(step)", expected: .init(lostAtMost: 21)) { b in
            FakeScribe.shared.datedAfter = 0.9
            FakeScribe.shared.speed = 5
            await b.start(); await b.wait(16)
            async let outage: Void = FakeScribe.shared.refuse(for: 3)
            await b.wait(1.5); b.recorder.stop(); await outage
            await b.wait(1.5 + 0.4 * Double(step)); FakeScribe.shared.cut(); await b.closed()
        }
    }

    /// Plus personne ne parle depuis un moment quand on arrête : ni attente sans fin, ni trou, ni réouverture.
    private static let silentStops = (0..<8).map { step in
        Scenario(name: "silent-stop-\(step)", expected: .init(gaps: 0...0, closesWithin: 8, tokensAtMost: 2)) { b in
            FakeScribe.shared.datedAfter = 1.5
            await b.start(); await b.wait(8); FakeMac.shared.silence(both); await b.wait(0.4 + 0.75 * Double(step)); await b.stop()
        }
    }

    /// Une source n'a rien dit depuis longtemps : sa dernière réponse à un ping peut avoir trois secondes.
    private static let oneSidedStops = (0..<42).map { step in
        Scenario(name: "one-sided-stop-\(step)", expected: .init(gaps: 0...0, closesWithin: 8, tokensAtMost: 2)) { b in
            FakeMac.shared.silence([.microphone])
            await b.start(); await b.wait(12 + 0.075 * Double(step)); await b.stop()
        }
    }

    /// Le réseau se tait quand quelqu'un commence une phrase, plus longtemps que les 20 s gardées.
    private static let freezes = (0..<10).map { step in
        Scenario(name: "freeze-45s-\(step)", expected: .init(lostAtMost: 45)) { b in
            await b.start(); await b.wait(8 + 0.31 * Double(step)); await FakeScribe.shared.freeze(for: 45); await b.wait(25); await b.stop()
        }
    }

    /// Les pannes qui durent, et une réunion plus longue que deux jetons.
    static let long: [Scenario] = freezes + [
        Scenario(name: "renewal", expected: .init(lostAtMost: 0, tokensAtMost: 6, reconnectionsAtMost: 0)) { b in
            await b.start(); await b.wait(2 * 1800 + 60); await b.stop()
        },
        // La plage d'avant la pause ne doit ni arrêter la réunion dix minutes plus tard, ni garder ses mots pour elle.
        Scenario(name: "pause-offline-10m") { b in
            await b.start(); await b.wait(8)
            async let outage: Void = FakeScribe.shared.refuse(for: 5)
            await b.wait(3); b.recorder.pause(); await outage; await b.wait(2); b.recorder.resume(); await b.wait(640); await b.stop()
        },
        Scenario(name: "elevenlabs-down-9m", expected: .init(lostAtMost: 570, tokensAtMost: 80)) { b in
            await b.start(); await b.wait(8); await FakeScribe.shared.refuse(for: 540, souffleAnswers: true); await b.wait(45); await b.stop()
        },
        Scenario(name: "no-network-9m", expected: .init(lostAtMost: 540)) { b in
            await b.start(); await b.wait(8); await FakeScribe.shared.refuse(for: 540); await b.wait(25); await b.stop()
        },
    ]

    /// Une longue réunion, avec de quoi la bousculer au hasard toutes les 20 à 90 s.
    static func soak(seconds: Double) -> Scenario {
        Scenario(name: "soak", expected: .init(tokensAtMost: 300)) { b in
            await b.start()
            let end = ContinuousClock.now + .seconds(seconds)
            while ContinuousClock.now < end {
                await b.wait(.random(in: 20...90))
                switch Int.random(in: 0..<5) {
                case 0: b.say("cut"); FakeScribe.shared.cut()
                case 1:
                    let seconds = Double.random(in: 2...20)
                    b.say("no network"); await FakeScribe.shared.refuse(for: seconds)
                    b.mayLose += max(0, seconds - 8) // jusqu'à 12 s de plus pour revenir, 20 s gardées
                case 2:
                    let seconds = Double.random(in: 5...25)
                    b.say("frozen network"); await FakeScribe.shared.freeze(for: seconds)
                    b.mayLose += max(0, seconds - 3) // une ouverture commencée pendant le silence tient 8 s
                case 3: b.say("headphones"); await FakeMac.shared.unplug(both, for: .random(in: 1.3...3))
                default: b.say("pause"); b.recorder.pause(); await b.wait(.random(in: 0.3...8)); b.recorder.resume()
                }
            }
            await b.wait(15); await b.stop()
        }
    }
}
