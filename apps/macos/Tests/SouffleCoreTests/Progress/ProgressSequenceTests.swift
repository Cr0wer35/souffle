import Foundation
import SouffleCore
import Testing

/// Toutes les suites courtes d'événements, rejouées depuis quelques états de départ contre un faux serveur, avec cinq
/// règles vérifiées après chacune : les erreurs de la suppression du compte et de la remise à zéro étaient des erreurs
/// d'ordre que les tests d'un cas ne voyaient pas (plan, « Tried and failed »).
@Suite("Progress: every short sequence of events, against a fake server")
struct ProgressSequenceTests {
    /// La longueur des suites, état de départ non compris.
    static let longest = 5

    @Test("(a) a word is counted once, unless the plan lets it go; (b) an erase empties only an account it is owed to; (c) « en attente » only while an erase waits; (d) an owed erase is made, and each total ends as the plan says; (e) no reset while the session's account is unknown",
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
    /// « Remettre à zéro », quand le bouton le permet.
    case reset
    case dictate
    /// Tout ce qui peut partir part.
    case sync
    /// Ce Mac est copié sur un autre, où la suite continue ; le Mac d'origine dicte encore une fois, puis envoie ce
    /// qu'il garde à la fin. Une seule copie par suite.
    case copy

    static let alphabet: [SequenceEvent] = [
        .signIn(Fixture.accountA), .signIn(Fixture.accountB), .read, .signOut, .deleteAccount, .reset, .dictate, .sync,
        .copy,
    ]

    var description: String {
        switch self {
        case .signIn(let account): "sign in \(SequenceWorld.name(account))"
        case .read: "read"
        case .signOut: "sign out"
        case .deleteAccount: "delete account"
        case .reset: "reset"
        case .dictate: "dictate"
        case .sync: "sync"
        case .copy: "copy to another Mac"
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

/// Le faux serveur, le Mac où la suite se joue, et celui dont il est la copie s'il y en a un.
struct SequenceWorld {
    /// C ne se connecte qu'à la fin : ce qui n'a jamais été envoyé, quand A et B sont supprimés, va à lui.
    static let accounts = [Fixture.accountA, Fixture.accountB, UUID(uuidString: "00000000-0000-0000-0000-00000000000C")!]

    private var server = ProgressFakeServer(accounts: accounts)
    private var mac: SequenceMac
    /// Le Mac d'origine, après une copie : il ne fait plus qu'envoyer, à la fin.
    private var original: SequenceMac?
    /// Combien de dictées ont été faites, tous Mac réunis : le numéro de la prochaine.
    private var dictations: Int

    init(ledger: ProgressLedger, legacyDictations: Int = 0) {
        mac = SequenceMac(ledger: ledger, legacyDictations: legacyDictations)
        dictations = legacyDictations
    }

    static func name(_ account: UUID) -> String {
        ["A", "B", "C"][accounts.firstIndex(of: account)!]
    }

    func allows(_ event: SequenceEvent) -> Bool {
        switch event {
        case .signIn(let account): mac.session == nil && !server.deleted.contains(account)
        case .read, .signOut, .deleteAccount, .sync: mac.session != nil
        case .reset: mac.resetIsOffered
        case .dictate: true
        case .copy: original == nil
        }
    }

    mutating func apply(_ event: SequenceEvent) {
        switch event {
        case .signIn(let account): mac.signIn(account)
        case .read: mac.read(from: server)
        case .signOut: mac.close()
        case .deleteAccount: mac.deleteAccount(on: &server)
        case .reset: mac.reset(server: server)
        case .dictate:
            mac.dictate(dictations)
            dictations += 1
        case .sync: mac.sync(with: &server)
        case .copy:
            var left = mac
            mac.foundToBeACopy()
            left.dictateAfterBeingCopied(dictations)
            dictations += 1
            original = left
        }
    }

    /// Le prochain lot part et compte, mais la réponse se perd.
    mutating func sendWithoutAnswer() {
        mac.sendWithoutAnswer(to: &server)
    }

    // MARK: - Les règles

    /// Les règles enfreintes par l'état où la suite s'arrête, puis une fois que chaque Mac a tout envoyé, dans chaque
    /// ordre.
    func brokenRules() -> [String] {
        var rules: [String] = []
        if mac.resetIsOffered != mac.plan.canErase(sessionOpen: mac.session != nil) {
            rules.append(mac.resetIsOffered ? "(e) « Remettre à zéro » offered while the session's account is not known"
                                            : "(e) « Remettre à zéro » refused though its account is known")
        }
        for end in ends() {
            rules += end.brokenAfterTheFlush(before: self).filter { !rules.contains($0) }
        }
        return rules
    }

    /// Chaque fin possible : ce Mac envoie tout, le Mac d'origine aussi, avant ou après lui ; et, si sa connexion
    /// attendait encore son total à la copie, qu'elle le lise ou se ferme avant.
    private func ends() -> [SequenceWorld] {
        guard let original else { return [flushed(originalFirst: false, originalReads: true)] }
        let reads = original.session == nil || original.plan.sessionKnown ? [true] : [true, false]
        return reads.flatMap { reads in
            [false, true].map { flushed(originalFirst: $0, originalReads: reads) }
        }
    }

    private func flushed(originalFirst: Bool, originalReads: Bool) -> SequenceWorld {
        var world = self
        if originalFirst { world.original?.flush(to: &world.server, readingFirst: originalReads) }
        world.mac.flush(to: &world.server, readingFirst: true)
        if !originalFirst { world.original?.flush(to: &world.server, readingFirst: originalReads) }
        return world
    }

    /// `before` : le monde avant que tout soit envoyé.
    private func brokenAfterTheFlush(before: SequenceWorld) -> [String] {
        var rules = server.countedTwice.sorted().map { "(a) dictation \($0) counted twice in one total" }
        // (c) : une remise à zéro dite en attente part au premier envoi qui peut la porter. Sauf celle d'un compte
        // supprimé avant que son total l'ait nommé (`ProgressPlanModel.ownedByAStrandedAccount`) : elle attend un
        // compte qui n'existe plus (plan, « Known limits »).
        if before.mac.ledger.state == .erasePending, mac.erasesAsked == before.mac.erasesAsked,
           !before.mac.plan.ownedByAStrandedAccount {
            rules.append("(c) « en attente » shown, but no erase is sent")
        }
        var macs: [(name: String, mac: SequenceMac, other: SequenceMac?)] = [("this Mac", mac, original)]
        if let original { macs.append(("the original Mac", original, mac)) }
        var senders: [Sender] = []
        for (name, one, other) in macs {
            // Un total vidé par l'autre Mac depuis la copie : ce que ce Mac y avait, ou allait y envoyer avec le
            // numéro d'avant, ne compte plus (plan, « Remettre à zéro »).
            let erasedElsewhere = other?.erased ?? []
            rules += one.brokenAfterTheFlush(name: name, server: server, erasedElsewhere: erasedElsewhere)
            senders.append(Sender(plan: one.plan, erasedElsewhere: erasedElsewhere))
        }
        return rules + totalsAgainstThePlan(of: senders)
    }

    /// Ce que le plan attend d'un Mac, et les comptes dont l'autre Mac a vidé le total depuis la copie.
    private struct Sender {
        let plan: ProgressPlanModel
        let erasedElsewhere: Set<UUID>
    }

    /// (d) : le total de chaque compte tient les dictées que le plan y envoie, et aucune autre : ni effacée par une
    /// remise à zéro, ni d'un autre compte. Compter une dictée « même effacée depuis » ne dirait pas qu'une remise à
    /// zéro a été défaite.
    private func totalsAgainstThePlan(of senders: [Sender]) -> [String] {
        var rules: [String] = []
        for account in Self.accounts {
            guard let counted = server.dictations(of: account) else { continue }
            for index in 0..<dictations {
                let sent = senders.filter { $0.plan.destinations[index] == account }
                if counted.contains(index), sent.isEmpty {
                    rules.append("(d) dictation \(index) still in \(Self.name(account))'s total, where the plan does not send it")
                }
                let owed = sent.contains { !$0.plan.mayBeLost.contains(index) && !$0.erasedElsewhere.contains(account) }
                if !counted.contains(index), owed {
                    rules.append("(d) dictation \(index) missing from \(Self.name(account))'s total")
                }
            }
        }
        return rules
    }
}

/// Un Mac : son registre, ce que le plan attend de lui, sa connexion, et ce que le serveur a répondu à ses envois.
struct SequenceMac {
    private(set) var ledger: ProgressLedger
    private(set) var plan = ProgressPlanModel()
    private(set) var session: UUID?
    /// Les dictées que ce Mac garde ou a gardées : les siennes, et celles du Mac dont il est la copie.
    private var dictations: Set<Int> = []
    /// Pour chaque dictée, les comptes qui la tiennent d'un lot envoyé par ce Mac.
    private var accepted: [Int: Set<UUID>] = [:]
    /// Pour chaque compte à qui ce Mac doit une remise à zéro, combien le serveur lui en avait appliqué quand elle a
    /// été faite.
    private var owedSince: [UUID: Int] = [:]
    /// Les `DELETE` envoyés, qu'ils aient effacé ou non.
    private(set) var erasesAsked = 0
    /// Les comptes dont ce Mac a vidé le total depuis la copie.
    private(set) var erased: Set<UUID> = []
    /// Les comptes qui ont refusé un lot de ce Mac comme fait avant leur dernière remise à zéro.
    private var refusedBy: Set<UUID> = []
    /// Les règles enfreintes en chemin.
    private var broken: [String] = []

    init(ledger: ProgressLedger, legacyDictations: Int) {
        self.ledger = ledger
        self.ledger.checkMachine(number: "the original Mac", salt: Fixture.salt)
        for index in 0..<legacyDictations {
            plan.dictated(index, sessionOpen: false)
            dictations.insert(index)
        }
    }

    /// Ce que le bouton « Remettre à zéro » demande au registre avant de s'offrir.
    var resetIsOffered: Bool {
        ledger.canErase(sessionOpen: session != nil)
    }

    mutating func signIn(_ account: UUID) {
        session = account
        ledger.sessionOpened()
        plan.sessionOpened()
    }

    /// Déconnexion, ou session refusée par le serveur.
    mutating func close() {
        session = nil
        ledger.sessionClosed()
        plan.sessionClosed()
    }

    /// La dictée `index` pèse `10^index` mots.
    mutating func dictate(_ index: Int) {
        let words = (0..<index).reduce(1) { value, _ in value * 10 }
        ledger.record(words: words, app: nil, style: .neutral, at: Fixture.at("2026-12-11T12:00:00"), calendar: Fixture.paris)
        plan.dictated(index, sessionOpen: session != nil)
        dictations.insert(index)
    }

    /// « Remettre à zéro », offert par le bouton. `server` : pour savoir, à la fin, si l'effacement dû a bien été
    /// fait après.
    mutating func reset(server: ProgressFakeServer) {
        let sessionOpen = session != nil
        ledger.eraseEverywhere(sessionOpen: sessionOpen)
        guard plan.canErase(sessionOpen: sessionOpen) else {
            plan.emptiedOutsideThePlan()
            return
        }
        if let account = plan.erasedHere() { owedSince[account] = server.erasesApplied[account, default: 0] }
    }

    /// Comme `AccountModel.deleteAccount` : le registre l'apprend avant que la session soit oubliée.
    mutating func deleteAccount(on server: inout ProgressFakeServer) {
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

    mutating func read(from server: ProgressFakeServer) {
        let account = session!
        plan.read(account)
        ledger.received(server.total(account))
    }

    /// Comme `ProgressSync.run`, sans panne.
    mutating func sync(with server: inout ProgressFakeServer) {
        let account = session!
        for _ in 0..<50 {
            switch ledger.nextStep(now: Fixture.now) {
            case .read:
                read(from: server)
            case .erase(let id):
                erasesAsked += 1
                let answer = server.erase(id, of: account)
                let owed = plan.erasedOnServer(account)
                if answer.effective {
                    erased.insert(account)
                    if !owed { broken.append("(b) \(SequenceWorld.name(account)) erased without a reset made for it") }
                }
                ledger.erased(id: id, epoch: answer.epoch)
            case .send(let body, _):
                send(body, to: account, on: &server)
            case .done:
                return
            }
        }
        broken.append("sync never ends")
    }

    private mutating func send(_ body: ProgressBatchBody, to account: UUID, on server: inout ProgressFakeServer) {
        switch post(body, to: account, on: &server) {
        case .counted(let total, _): ledger.sent(body.id, total: total)
        case .reset(let epoch):
            refusedBy.insert(account)
            ledger.refused(epoch: epoch)
        }
    }

    /// Envoie le lot et note ce que le compte en tient : un lot déjà reçu d'un autre Mac sous le même identifiant ne
    /// compte que ce que le premier contenait.
    private mutating func post(_ body: ProgressBatchBody, to account: UUID,
                               on server: inout ProgressFakeServer) -> ProgressFakeServer.Answer {
        let answer = server.post(body, to: account)
        if case .counted(_, let kept) = answer {
            let held = ProgressFakeServer.dictations(in: body.words).intersection(ProgressFakeServer.dictations(in: kept))
            for index in held { accepted[index, default: []].insert(account) }
        }
        return answer
    }

    /// Le prochain lot part et compte, mais la réponse se perd.
    mutating func sendWithoutAnswer(to server: inout ProgressFakeServer) {
        guard case .send(let body, _) = ledger.nextStep(now: Fixture.now) else { return }
        _ = post(body, to: session!, on: &server)
    }

    // MARK: - Copie

    /// Ce Mac se lance avec le fichier d'un autre : le registre le voit au numéro du matériel.
    mutating func foundToBeACopy() {
        if ledger.checkMachine(number: "the copy", salt: Fixture.salt) != .copied { broken.append("the copy is not seen") }
        erased = []
    }

    /// Ce Mac vient d'être copié, ne le sait pas, et dicte encore. Cette dictée peut se perdre si elle rejoint un lot
    /// que la copie envoie aussi (plan, « What can be lost ») ; sans suivre quel lot est ouvert, ce modèle la laisse
    /// perdre dès qu'elle rejoint des dictées qu'aucun compte ne tient encore.
    mutating func dictateAfterBeingCopied(_ index: Int) {
        erased = []
        let joinsUncounted = plan.landing(sessionOpen: session != nil).contains { accepted[$0] == nil }
        dictate(index)
        if joinsUncounted { plan.letGo(index) }
    }

    /// Tout part : la connexion ouverte d'abord, puis chaque compte qui existe encore se connecte et envoie.
    /// `readingFirst` faux : la connexion ouverte se ferme avant que son total soit lu ; c'est aussi le cas quand son
    /// compte a été supprimé depuis l'autre Mac.
    mutating func flush(to server: inout ProgressFakeServer, readingFirst: Bool) {
        if let session {
            if readingFirst, !server.deleted.contains(session) { sync(with: &server) }
            close()
        }
        for account in SequenceWorld.accounts where !server.deleted.contains(account) {
            signIn(account)
            sync(with: &server)
            close()
        }
    }

    // MARK: - Les règles

    /// `erasedElsewhere` : les comptes dont l'autre Mac a vidé le total depuis la copie.
    func brokenAfterTheFlush(name: String, server: ProgressFakeServer, erasedElsewhere: Set<UUID>) -> [String] {
        var rules = broken
        let destinations = plan.destinations
        for index in dictations.sorted() {
            let accounts = accepted[index] ?? []
            if accounts.count > 1 { rules.append("(a) dictation \(index) sent to \(accounts.count) accounts by \(name)") }
            // Partie avec un compte supprimé depuis l'autre Mac, ou refusée après sa remise à zéro.
            let gone = destinations[index].map { server.deleted.contains($0) || erasedElsewhere.contains($0) } ?? false
            if accounts.isEmpty, !plan.mayBeLost.contains(index), !gone { rules.append("(a) dictation \(index) of \(name) lost") }
        }
        for account in refusedBy.subtracting(erasedElsewhere) {
            rules.append("(a) a batch of \(name) refused by \(SequenceWorld.name(account)), which no other Mac reset")
        }
        // (d) : une remise à zéro due à un compte qui existe encore a vidé son total, après avoir été faite.
        for (account, since) in owedSince where !server.deleted.contains(account) {
            if server.erasesApplied[account, default: 0] <= since {
                rules.append("(d) the reset \(name) owes to \(SequenceWorld.name(account)) never emptied its total")
            }
        }
        return rules
    }
}
