import Foundation
import SouffleCore
import Testing

/// Toutes les suites courtes d'événements, rejouées depuis quelques états de départ contre un faux serveur, avec trois
/// règles vérifiées après chacune : les erreurs de la suppression du compte étaient des erreurs d'ordre que les tests
/// d'un cas ne voyaient pas (plan, « Tried and failed »).
@Suite("Progress: every short sequence of events, against a fake server")
struct ProgressSequenceTests {
    /// La longueur des suites, état de départ non compris.
    static let longest = 5

    @Test("A word reaches the server at most once, and once unless the plan lets it go; an erase empties only the account it was made for; « en attente » only while an erase waits",
          arguments: SequenceStart.allCases, SequenceEvent.alphabet)
    func sequences(start: SequenceStart, first: SequenceEvent) throws {
        var world = try start.world()
        guard world.allows(first) else { return }
        world.apply(first)
        var failures: [String] = []
        var count = 0
        explore(world, events: [first], failures: &failures, count: &count)
        for failure in failures.prefix(5) { Issue.record("\(start): \(failure)") }
        #expect(failures.isEmpty, "\(failures.count) of \(count) sequences break a rule")
    }

    private func explore(_ world: SequenceWorld, events: [SequenceEvent], failures: inout [String], count: inout Int) {
        count += 1
        let broken = world.brokenRules()
        if !broken.isEmpty {
            failures.append("\(events.map(\.description).joined(separator: ", ")): \(broken.joined(separator: "; "))")
        }
        guard events.count < Self.longest else { return }
        for event in SequenceEvent.alphabet where world.allows(event) {
            var next = world
            next.apply(event)
            explore(next, events: events + [event], failures: &failures, count: &count)
        }
    }
}

enum SequenceEvent: Hashable, Sendable, CustomStringConvertible, CustomTestStringConvertible {
    case signIn(UUID)
    /// Le total de la connexion est lu, puis le réseau tombe.
    case read
    case signOut
    /// « Supprimer mon compte », connecté.
    case deleteAccount
    /// « Remettre à zéro ».
    case reset
    case dictate
    /// Tout ce qui peut partir part.
    case sync

    static let alphabet: [SequenceEvent] = [
        .signIn(Fixture.accountA), .signIn(Fixture.accountB), .read, .signOut, .deleteAccount, .reset, .dictate, .sync,
    ]

    var description: String {
        switch self {
        case .signIn(let account): account == Fixture.accountA ? "sign in A" : "sign in B"
        case .read: "read"
        case .signOut: "sign out"
        case .deleteAccount: "delete account"
        case .reset: "reset"
        case .dictate: "dictate"
        case .sync: "sync"
        }
    }

    var testDescription: String { description }
}

/// Les états de départ, construits par les mêmes événements, pour que le faux serveur et le registre s'accordent.
enum SequenceStart: CaseIterable, Sendable, CustomTestStringConvertible {
    /// Jamais envoyée, déconnecté, rien de dicté.
    case nobody
    /// Connecté à A, connu ; un lot compté dont la réponse s'est perdue, et une dictée pas encore envoyée.
    case ownerWithUnsent
    /// progress.json d'avant les comptes, déconnecté.
    case legacy
    /// Les lots de A de côté, B connecté et connu, une dictée de B pas encore envoyée.
    case asideWhileBOwns

    var testDescription: String { "\(self)" }

    func world() throws -> SequenceWorld {
        switch self {
        case .nobody:
            return SequenceWorld(ledger: ProgressLedger())
        case .ownerWithUnsent:
            var world = SequenceWorld(ledger: ProgressLedger())
            world.apply(.signIn(Fixture.accountA))
            world.apply(.sync)
            world.apply(.dictate)
            world.sendWithoutAnswer()
            world.apply(.dictate)
            return world
        case .legacy:
            // La dictée 0 : un mot.
            let file = #"""
            {"activeDays":["2026-12-11"],"apps":[],"dictations":1,"dictationsByDay":["2026-12-11",1],"unlocked":[],
             "words":1,"wordsByDay":["2026-12-11",1]}
            """#
            return SequenceWorld(ledger: try Fixture.migrated(file), legacyDictations: 1)
        case .asideWhileBOwns:
            var world = SequenceWorld(ledger: ProgressLedger())
            world.apply(.signIn(Fixture.accountA))
            world.apply(.sync)
            world.apply(.dictate)
            world.apply(.signOut)
            world.apply(.signIn(Fixture.accountB))
            world.apply(.read)
            world.apply(.dictate)
            return world
        }
    }
}

/// Le registre, le faux serveur, ce que le plan attend, et la connexion ouverte.
struct SequenceWorld {
    private var ledger: ProgressLedger
    /// Un compte qui ne se connecte qu'à la fin : ce qui n'a jamais été envoyé, quand A et B sont supprimés, va à lui.
    private static let accountC = UUID(uuidString: "00000000-0000-0000-0000-00000000000C")!

    private var server = ProgressFakeServer(accounts: [Fixture.accountA, Fixture.accountB, accountC])
    private var plan = ProgressPlanModel()
    private var session: UUID?
    private var dictations: Int
    /// Les règles enfreintes pendant les envois (un effacement de trop, un envoi sans fin).
    private var broken: [String] = []

    init(ledger: ProgressLedger, legacyDictations: Int = 0) {
        self.ledger = ledger
        dictations = legacyDictations
        for index in 0..<legacyDictations { plan.dictated(index, sessionOpen: false) }
    }

    func allows(_ event: SequenceEvent) -> Bool {
        switch event {
        case .signIn(let account): session == nil && !server.deleted.contains(account)
        case .read, .signOut, .deleteAccount, .sync: session != nil
        case .reset, .dictate: true
        }
    }

    mutating func apply(_ event: SequenceEvent) {
        switch event {
        case .signIn(let account):
            session = account
            ledger.sessionOpened()
            plan.sessionOpened()
        case .read:
            read()
        case .signOut:
            session = nil
            ledger.sessionClosed()
            plan.sessionClosed()
        case .deleteAccount:
            deleteAccount()
        case .reset:
            ledger.eraseEverywhere(sessionOpen: session != nil)
            plan.erasedHere(sessionOpen: session != nil)
        case .dictate:
            ledger.record(words: Self.words(of: dictations), app: nil, style: .neutral,
                          at: Fixture.at("2026-12-11T12:00:00"), calendar: Fixture.paris)
            plan.dictated(dictations, sessionOpen: session != nil)
            dictations += 1
        case .sync:
            sync()
        }
    }

    /// La dictée `index` pèse `10^index` mots.
    private static func words(of index: Int) -> Int {
        (0..<index).reduce(1) { value, _ in value * 10 }
    }

    /// Comme `AccountModel.deleteAccount` : le registre l'apprend avant que la session soit oubliée.
    private mutating func deleteAccount() {
        let account = session!
        let wiped = ledger.accountDeleted()
        if wiped != plan.sessionKnown {
            broken.append(wiped ? "deletion wiped this Mac's progress for an account it did not know"
                                : "deletion kept the progress of the deleted account")
        }
        ledger.sessionClosed()
        server.delete(account)
        plan.accountDeleted(account)
        session = nil
    }

    private mutating func read() {
        let account = session!
        plan.read(account)
        ledger.received(server.total(account))
    }

    /// Comme `ProgressSync.run`, sans panne.
    private mutating func sync() {
        let account = session!
        for _ in 0..<50 {
            switch ledger.nextStep(now: Fixture.now) {
            case .read:
                read()
            case .erase(let id):
                let answer = server.erase(id, of: account)
                if answer.effective, !plan.erasedOnServer(account) {
                    broken.append("(b) \(name(account)) erased without a reset made for it")
                }
                ledger.erased(id: id, epoch: answer.epoch)
            case .send(let body, _):
                switch server.post(body, to: account) {
                case .counted(let total): ledger.sent(body.id, total: total)
                case .reset(let epoch): ledger.refused(epoch: epoch)
                }
            case .done:
                return
            }
        }
        broken.append("sync never ends")
    }

    /// Le prochain lot part et compte, mais la réponse se perd.
    mutating func sendWithoutAnswer() {
        guard case .send(let body, _) = ledger.nextStep(now: Fixture.now) else { return }
        _ = server.post(body, to: session!)
    }

    // MARK: - Les règles

    /// Après la suite : la connexion envoie tout, puis chaque compte qui existe encore se connecte et envoie tout.
    func brokenRules() -> [String] {
        var flushed = self
        if flushed.session != nil {
            flushed.sync()
            flushed.apply(.signOut)
        }
        for account in [Fixture.accountA, Fixture.accountB, Self.accountC] where !flushed.server.deleted.contains(account) {
            flushed.apply(.signIn(account))
            flushed.sync()
            flushed.apply(.signOut)
        }
        var rules = flushed.broken
        for index in 0..<dictations {
            let times = flushed.server.timesCounted(index)
            if times > 1 { rules.append("(a) dictation \(index) counted \(times) times") }
            if times == 0, !flushed.plan.mayBeLost.contains(index) { rules.append("(a) dictation \(index) lost") }
        }
        // (c) : une remise à zéro dite en attente part au premier envoi qui peut la porter. Sauf celle d'un compte
        // supprimé avant que son total l'ait nommé (`ProgressPlanModel.ownedByAStrandedAccount`) : elle attend un
        // compte qui n'existe plus, ce que ni le plan ni ce registre ne savent éviter.
        if ledger.state == .erasePending, flushed.server.erasesAsked == server.erasesAsked, !plan.ownedByAStrandedAccount {
            rules.append("(c) « en attente » shown, but no erase is sent")
        }
        return rules
    }

    private func name(_ account: UUID) -> String {
        switch account {
        case Fixture.accountA: "A"
        case Fixture.accountB: "B"
        default: "C"
        }
    }
}
