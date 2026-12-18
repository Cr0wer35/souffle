import Foundation

/// Tout ce que progress-ledger.json garde, et les règles de l'envoi au compte. Pur : l'heure, le calendrier, les fichiers
/// lus et les réponses du serveur sont donnés ; `ProgressSync` fait les appels, `ProgressStore` lit et écrit les fichiers.
public struct ProgressLedger: Codable, Equatable, Sendable {
    /// À quel compte va la progression de ce Mac.
    public enum Owner: Codable, Equatable, Sendable {
        /// Jamais envoyée : elle ira au premier compte connecté.
        case nobody
        case account(UUID)
    }

    /// Où en est l'envoi.
    public enum State: Equatable, Sendable {
        case neverSent
        case upToDate
        /// Des dictées attendent d'être envoyées.
        case waitingForTheNetwork
        /// Remise à zéro ici ; l'effacement du compte attend le serveur, avant tout envoi.
        case erasePending
    }

    /// Au plus un envoi par heure quand quelque chose a changé ; et toujours au lancement et après une connexion.
    public static let sendInterval: TimeInterval = 60 * 60

    public private(set) var owner = Owner.nobody
    /// Ce que ce Mac garde pour `owner`.
    private(set) var held = ProgressAccount()
    /// Les dictées faites depuis une connexion, tant que le total n'a pas dit de quel compte il s'agit ; vide quand il
    /// l'a dit. Le dernier lot reçoit les dictées ; ceux d'avant ont été fermés par une copie du Mac.
    private(set) var newcomers: [ProgressBatch] = []
    /// Ce que ce Mac garde pour les autres comptes connectés ici avant : envoyé quand chacun revient.
    private(set) var aside: [UUID: ProgressAccount] = [:]
    /// L'empreinte du numéro du matériel de ce Mac, pour reconnaître une copie.
    private(set) var machine: MachineMark?
    /// Remis à zéro connecté, avant que le total ait dit le compte de la connexion : l'identifiant de la remise à zéro,
    /// pour effacer le compte que le prochain total nomme ; oublié si la connexion se ferme avant.
    private(set) var eraseOnArrival: UUID?
    /// Les lots tirés de l'historique au premier lancement : laissés de côté si le premier compte a déjà des dictées,
    /// venues de ce Mac avant ou d'un autre.
    private(set) var historyBatches: Set<UUID> = []

    public init() {}

    /// Le fichier d'avant les comptes, `file`, écrit dans `calendar` : fermé tout de suite, il part tel quel. Son
    /// identifiant vient de ses octets : deux Mac copiés avant cette version l'envoient une fois, tant qu'aucun des deux
    /// n'a dicté sous l'ancienne version après la copie (son fichier n'est alors plus le même, ni son identifiant).
    private init(legacy: ProgressSnapshot, file: Data, calendar: Calendar, now: Date) {
        held.open = ProgressBatch(legacy: legacy, id: UUID(hashOf: file), writtenIn: calendar, now: now)
        held.seal()
    }

    /// Au lancement. `ledger` : progress-ledger.json, écrit par cette version ; une erreur s'il est illisible.
    /// `legacy` : progress.json, lu une seule fois pour migrer et jamais réécrit (une version plus ancienne le relit,
    /// tant qu'une remise à zéro ou la suppression du compte ne l'a pas effacé). Sans l'un ni l'autre, l'historique, sans
    /// rien célébrer.
    public static func loaded(ledger: Data?, legacy: Data?, history: [DictationRecord],
                              calendar: Calendar, now: Date) throws -> ProgressLedger {
        if let ledger { return try JSONDecoder().decode(Self.self, from: ledger) }
        if let legacy, let snapshot = try? JSONDecoder().decode(ProgressSnapshot.self, from: legacy) {
            return ProgressLedger(legacy: snapshot, file: legacy, calendar: calendar, now: now)
        }
        return seeded(from: history, calendar: calendar)
    }

    /// L'historique ne garde pas le style : ces dictées comptent comme neutres.
    private static func seeded(from records: [DictationRecord], calendar: Calendar) -> ProgressLedger {
        var ledger = ProgressLedger()
        for record in records.sorted(by: { $0.date < $1.date }) {
            ledger.record(words: record.words, app: record.appName, style: .neutral, at: record.date, calendar: calendar)
        }
        ledger.held.seal()
        ledger.historyBatches = Set(ledger.held.sealed.map(\.id))
        return ledger
    }

    /// La progression de ce Mac est gardée avec un compte, même déconnecté : la remettre à zéro l'efface aussi sur le
    /// serveur.
    public var belongsToAnAccount: Bool { owner != .nobody }

    /// Le total a dit le compte de la connexion : c'est celui de ce Mac.
    private var sessionAccountKnown: Bool { owner != .nobody && newcomers.isEmpty }

    public var state: State {
        if held.pendingErase != nil || eraseOnArrival != nil { return .erasePending }
        if owner == .nobody { return .neverSent }
        return held.hasUnsent || newcomers.contains { !$0.isEmpty } ? .waitingForTheNetwork : .upToDate
    }

    /// `lastAttempt` : le dernier envoi tenté depuis le lancement.
    public func sendDue(lastAttempt: Date?, now: Date) -> Bool {
        guard state != .upToDate else { return false }
        return lastAttempt.map { now.timeIntervalSince($0) >= Self.sendInterval } ?? true
    }

    // MARK: - Connexion

    /// Une connexion vient de s'ouvrir, peut-être à un autre compte : ce qui se dicte ensuite attend le total, qui dit
    /// lequel. Une progression jamais envoyée n'attend pas : elle va au premier compte, quel qu'il soit. Ce qui attendait
    /// le compte d'une connexion d'avant va à la progression de ce Mac, comme à une déconnexion ; sa remise à zéro est
    /// oubliée.
    public mutating func sessionOpened() {
        // Une connexion remplacée sans avoir été fermée ici : ses dictées vont au compte de ce Mac, celui de la nouvelle
        // connexion seulement si c'est le même.
        sessionClosed()
        guard owner != .nobody else { return }
        newcomers = [ProgressBatch(epoch: nil)]
    }

    /// La connexion est fermée (déconnexion, session refusée par le serveur) : ce qui s'y est dicté avant que son total
    /// ait dit son compte va à la progression de ce Mac, celle du compte d'avant, comme toute dictée faite déconnecté :
    /// au numéro de ce compte, sans les apps déjà comptées pour lui. Chaque lot y entre fermé, avec son identifiant :
    /// une dictée ne change jamais de lot, car une copie de ce Mac garde peut-être le même, que le serveur ne compte
    /// qu'une fois. Une remise à zéro faite pour ce compte inconnu n'attend plus : elle a vidé ce Mac, et rien ne dira
    /// plus quel compte effacer.
    public mutating func sessionClosed() {
        for var batch in newcomers where !batch.isEmpty {
            batch.epoch = held.open.epoch
            batch.forget(apps: held.sentApps)
            held.sealed.append(batch)
        }
        newcomers = []
        eraseOnArrival = nil
    }

    // MARK: - Dictées

    /// Ce qu'une dictée a changé, pour célébrer au bon moment.
    public struct Change: Equatable, Sendable {
        public let newAchievements: [Achievement]
        public let goalJustReached: Bool
        public let levelUp: Bool
    }

    /// Ce que les écrans montrent : le dernier total et ce qui n'est pas encore envoyé.
    public var view: ProgressView {
        ProgressView(total: held.total, batches: held.batches + newcomers)
    }

    /// Compte une dictée. `app` : son nom, gardé sur ce Mac jusqu'à l'envoi, qui ne le fait partir qu'en empreinte.
    /// Les badges, le niveau et l'objectif se mesurent sur le total : un badge déjà au total n'est jamais regagné.
    @discardableResult
    public mutating func record(words: Int, app: String?, style: AppStyle, at date: Date, calendar: Calendar,
                                goal: Int = DailyGoal.defaultTarget) -> Change {
        let before = view
        let day = DayKey(date, calendar: calendar)
        let sentApps = newcomers.isEmpty ? held.sentApps : []
        let app = app.flatMap { $0.isEmpty || sentApps.contains($0) ? nil : $0 }
        receiving { $0.add(words: words, app: app, style: style, day: day) }
        let after = view
        let streak = after.streak(now: date, calendar: calendar)
        let hour = calendar.component(.hour, from: date)
        let earned = Achievement.allCases.filter {
            after.unlocked[$0] == nil && $0.isEarned(by: after, streak: streak, dictationHour: hour)
        }
        earned.forEach { badge in receiving { $0.earn(badge, at: date) } }
        let reached = { (progress: ProgressView) in
            DailyGoal(wordsToday: progress.wordsToday(now: date, calendar: calendar), target: goal).isReached
        }
        return Change(newAchievements: earned,
                      goalJustReached: !reached(before) && reached(after),
                      levelUp: Level(totalWords: after.words).number > Level(totalWords: before.words).number)
    }

    /// Le lot qui reçoit les dictées : celui de la connexion qui attend son compte, sinon le lot ouvert.
    private mutating func receiving(_ change: (inout ProgressBatch) -> Void) {
        if newcomers.isEmpty { change(&held.open) } else { change(&newcomers[newcomers.count - 1]) }
    }

    // MARK: - Réponses du serveur

    /// Le total du compte connecté (`GET`, ou la réponse à un lot). Le premier compte qui le lit prend la progression
    /// jamais envoyée ; un autre compte que celui de ce Mac met la sienne de côté, et retrouve celle gardée pour lui.
    /// Arriver ne fait rien célébrer : seule une dictée le fait.
    public mutating func received(_ total: ProgressTotal) {
        let cameBack = switchTo(total)
        if let id = eraseOnArrival {
            // Ce que ce Mac gardait pour ce compte date d'avant la remise à zéro ; ce qui s'est dicté depuis attend
            // dans `newcomers`, ou dans le lot ouvert d'une progression jamais envoyée.
            if cameBack { held.empty(at: nil) }
            held.pendingErase = id
            eraseOnArrival = nil
        }
        held.sealed += newcomers.filter { !$0.isEmpty }
        newcomers = []
        held.take(total)
    }

    /// Le compte du total devient celui de ce Mac. Vrai quand il retrouve ce qui était gardé de côté pour lui.
    private mutating func switchTo(_ total: ProgressTotal) -> Bool {
        switch owner {
        case .nobody:
            owner = .account(total.account)
            if total.dictations > 0 { held.sealed.removeAll { historyBatches.contains($0.id) } }
            historyBatches = []
            // Gardé de côté pour ce compte avant la suppression d'un autre : il le retrouve, et ce qui s'est dicté
            // depuis part avec, en lots à lui. Sauf remise à zéro en attente : ce qui était de côté date d'avant elle.
            if let kept = aside.removeValue(forKey: total.account), eraseOnArrival == nil {
                let since = held.batches.filter { !$0.isEmpty }
                held = kept
                held.sealed += since
            }
            return false
        case .account(let current) where current != total.account:
            aside[current] = held
            let kept = aside.removeValue(forKey: total.account)
            held = kept ?? ProgressAccount()
            owner = .account(total.account)
            return kept != nil
        case .account:
            return false
        }
    }

    /// Le serveur a refusé un lot fait avant la dernière remise à zéro du compte, faite sur un autre Mac : ce Mac vide son
    /// lot et le total gardé, et prend le numéro du compte.
    public mutating func refused(epoch: Int) {
        held.empty(at: epoch)
    }

    /// Le total du compte est effacé sur le serveur par la remise à zéro `id` : ce qui s'est dicté ici depuis compte avec
    /// le nouveau numéro. La réponse à une autre remise à zéro que celle qui attend (une plus ancienne, ou celle d'un
    /// autre compte) ne change rien : celle qui attend part encore.
    public mutating func erased(id: UUID, epoch: Int) {
        guard held.pendingErase == id else { return }
        held.pendingErase = nil
        held.move(to: epoch)
        held.total = nil
    }

    /// Le lot `id` est compté.
    public mutating func sent(_ id: UUID, total: ProgressTotal) {
        held.remove(id)
        received(total)
    }

    /// Le serveur dit le lot `id` mal formé : c'est un défaut de l'app, le renvoyer donnerait la même réponse.
    public mutating func rejected(_ id: UUID) {
        held.sealed.removeAll { $0.id == id }
    }

    // MARK: - Remettre à zéro

    /// Tout se vide ici tout de suite. Sur le serveur, avant tout envoi, par un identifiant tiré maintenant et gardé
    /// jusqu'à la réponse : connecté, le compte de la connexion, dès que son total le nomme s'il ne l'a pas encore fait ;
    /// déconnecté, le compte à qui va cette progression, à la prochaine connexion à ce compte. Jamais envoyée et
    /// déconnecté : rien à effacer ailleurs.
    public mutating func eraseEverywhere(sessionOpen: Bool) {
        let id = UUID()
        let accountKnown = sessionAccountKnown
        newcomers = newcomers.isEmpty ? [] : [ProgressBatch(epoch: nil)]
        historyBatches = []
        held.empty(at: held.server?.epoch)
        held.pendingErase = nil
        eraseOnArrival = nil
        if sessionOpen, !accountKnown {
            eraseOnArrival = id
        } else if held.server != nil {
            held.pendingErase = id
        }
    }

    // MARK: - Compte supprimé

    /// Le compte de la connexion est supprimé, appelé avant que la connexion soit fermée. Si le total a dit que c'était
    /// celui de ce Mac, sa progression part avec lui : ni lots, ni total, ni effacement qui attend ; ce qui se dicte
    /// ensuite ira au premier compte connecté. Vrai dans ce cas seulement. Ce qui est gardé de côté pour d'autres comptes
    /// reste.
    @discardableResult
    public mutating func accountDeleted() -> Bool {
        guard sessionAccountKnown else {
            // Le total n'a pas dit le compte de la connexion : ce qui attendait de le savoir part avec lui, la
            // progression de ce Mac reste à son compte, ou au premier.
            newcomers = []
            eraseOnArrival = nil
            return false
        }
        owner = .nobody
        held = ProgressAccount()
        historyBatches = []
        return true
    }

    // MARK: - Mac copié

    /// Au lancement. `number` : le numéro du matériel, nil s'il ne se lit pas ; `salt` : tiré au hasard, pour une
    /// nouvelle empreinte. Un autre numéro que celui gardé : ce fichier a été copié d'un autre Mac (assistant de
    /// migration, Time Machine). Les lots copiés gardent leur identifiant : celui que les deux Mac envoient ne compte
    /// qu'une fois, et rien n'est perdu si l'autre Mac n'envoie plus. Les lots ouverts sont fermés ici, et chaque lot
    /// qui s'ouvre à leur place tire son identifiant sur cette copie, même quand il n'y avait rien à fermer : ce qui se
    /// dicte sur la copie ne part jamais sous un identifiant où l'autre Mac dicte encore.
    @discardableResult
    public mutating func checkMachine(number: String?, salt: Data) -> MachineCheck {
        guard let number else { return .unknown }
        guard let machine else {
            machine = MachineMark(number: number, salt: salt)
            return .firstSeen
        }
        if machine.isOf(number) { return .same }
        held.closeForACopy()
        for account in aside.keys { aside[account]?.closeForACopy() }
        if !newcomers.isEmpty { newcomers.append(ProgressBatch(epoch: nil)) }
        self.machine = MachineMark(number: number, salt: salt)
        return .copied
    }

    // MARK: - Le prochain appel

    /// Lire le total tant que le compte, son sel ou son total ne sont pas connus ; sinon envoyer le prochain lot. Le lot
    /// ouvert n'est fermé qu'une fois les lots déjà fermés comptés. `now` : pour les jours que le serveur accepte.
    public mutating func nextStep(now: Date) -> ProgressSyncStep {
        guard owner != .nobody, newcomers.isEmpty, let server = held.server else { return .read }
        if let id = held.pendingErase { return .erase(id: id) }
        if held.sealed.isEmpty { held.seal() }
        if let batch = held.sealed.first {
            let sent = batch.body(epoch: batch.epoch ?? server.epoch, salt: server.salt, now: now)
            return .send(sent.body, leftOut: sent.leftOut)
        }
        return held.total == nil ? .read : .done
    }
}

/// Ce que `ProgressSync` doit faire ensuite.
public enum ProgressSyncStep: Equatable, Sendable {
    /// `GET /v1/me/progress`.
    case read
    /// `DELETE /v1/me/progress`, avec l'identifiant de la remise à zéro.
    case erase(id: UUID)
    /// `POST /v1/me/progress/batches`. `leftOut` : les jours, styles et badges laissés hors du lot, que le serveur
    /// refuserait.
    case send(ProgressBatchBody, leftOut: Int)
    case done
}

/// Ce que `checkMachine` a trouvé.
public enum MachineCheck: Equatable, Sendable {
    case firstSeen
    case same
    case copied
    /// Le numéro du matériel ne se lit pas : pas de vérification.
    case unknown
}

/// `sha256(sel ‖ numéro du matériel)` : reconnaît ce Mac sans garder son numéro.
struct MachineMark: Codable, Equatable, Sendable {
    let salt: Data
    let hash: String

    init(number: String, salt: Data) {
        self.salt = salt
        hash = saltedHash(number, salt: salt)
    }

    func isOf(_ number: String) -> Bool {
        saltedHash(number, salt: salt) == hash
    }
}

/// Ce que ce Mac garde pour un compte : son dernier total, et ce qui n'est pas encore compté.
struct ProgressAccount: Codable, Equatable, Sendable {
    /// Le numéro de remise à zéro et le sel du compte, connus dès le premier total.
    struct Server: Codable, Equatable, Sendable {
        var epoch: Int
        let salt: Data
    }

    var server: Server?
    var total: ProgressTotal?
    /// Fermés pour l'envoi : chacun repart avec son identifiant tant qu'il n'est pas compté.
    var sealed: [ProgressBatch] = []
    var open = ProgressBatch(epoch: nil)
    /// Les apps déjà comptées pour ce compte depuis ce Mac.
    var sentApps: Set<String> = []
    /// Remis à zéro ici : l'identifiant de la remise à zéro, gardé jusqu'à ce que le serveur ait effacé le total du
    /// compte, avant tout lot. Un total d'un autre numéro ne l'annule pas : ce qu'un autre Mac a envoyé depuis est
    /// effacé aussi.
    var pendingErase: UUID?

    var hasUnsent: Bool { !sealed.isEmpty || !open.isEmpty }

    var batches: [ProgressBatch] { sealed + [open] }

    /// Un autre numéro que celui connu : le compte a été remis à zéro ailleurs, ce qui a été fait avant ne compte plus.
    /// Sauf si un effacement attend : tout ce qui est gardé ici date d'après la remise à zéro de ce Mac.
    mutating func take(_ total: ProgressTotal) {
        if let server, server.epoch != total.epoch, pendingErase == nil {
            sealed.removeAll { $0.epoch != nil }
            if open.epoch != nil { open = ProgressBatch(epoch: total.epoch) }
            sentApps = []
        }
        server = Server(epoch: total.epoch, salt: total.salt)
        for index in sealed.indices where sealed[index].epoch == nil { sealed[index].epoch = total.epoch }
        if open.epoch == nil { open.epoch = total.epoch }
        self.total = pendingErase == nil ? total : nil
    }

    /// Plus rien de gardé pour ce compte, sauf son numéro, s'il est connu, son sel et l'effacement qui attend.
    mutating func empty(at epoch: Int?) {
        sealed = []
        open = ProgressBatch(epoch: epoch)
        sentApps = []
        total = nil
        if let epoch { server?.epoch = epoch }
    }

    /// Tous les lots comptent avec ce numéro : ils ont été faits après la remise à zéro qui le donne.
    mutating func move(to epoch: Int) {
        server?.epoch = epoch
        for index in sealed.indices { sealed[index].epoch = epoch }
        open.epoch = epoch
    }

    mutating func seal() {
        guard !open.isEmpty else { return }
        sealed += open.split()
        open = ProgressBatch(epoch: server?.epoch)
    }

    /// Ce fichier vient d'un autre Mac : le lot ouvert se ferme avec son identifiant, que les deux Mac partagent, et
    /// celui qui le remplace en tire un ici. Vide, il n'est pas gardé, mais il est remplacé aussi : l'autre Mac y dicte
    /// encore.
    mutating func closeForACopy() {
        seal()
        open = ProgressBatch(epoch: open.epoch)
    }

    mutating func remove(_ id: UUID) {
        guard let index = sealed.firstIndex(where: { $0.id == id }) else { return }
        let counted = sealed.remove(at: index).apps
        sentApps.formUnion(counted)
        open.forget(apps: counted)
    }
}

extension ProgressLedger {
    private enum CodingKeys: String, CodingKey {
        case owner, held, newcomers, aside, machine, eraseOnArrival, historyBatches
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        owner = try container.decode(Owner.self, forKey: .owner)
        held = try container.decode(ProgressAccount.self, forKey: .held)
        newcomers = try container.decodeIfPresent([ProgressBatch].self, forKey: .newcomers) ?? []
        aside = try container.decodeIfPresent([UUID: ProgressAccount].self, forKey: .aside) ?? [:]
        machine = try container.decodeIfPresent(MachineMark.self, forKey: .machine)
        eraseOnArrival = try container.decodeIfPresent(UUID.self, forKey: .eraseOnArrival)
        historyBatches = try container.decodeIfPresent(Set<UUID>.self, forKey: .historyBatches) ?? []
    }
}
