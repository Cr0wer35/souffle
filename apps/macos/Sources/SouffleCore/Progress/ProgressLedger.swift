import Foundation

/// Tout ce que progress.json garde, et les règles de l'envoi au compte. Pur : l'heure, le calendrier et les réponses du
/// serveur sont donnés ; `ProgressSync` fait les appels, `ProgressStore` écrit le fichier.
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
        /// Remise à zéro ici, à faire sur le serveur avant tout envoi.
        case erased
    }

    /// Au plus un envoi par heure quand quelque chose a changé ; et toujours au lancement et après une connexion.
    public static let sendInterval: TimeInterval = 60 * 60

    public private(set) var owner = Owner.nobody
    /// Ce que ce Mac garde pour `owner`.
    private(set) var held = ProgressAccount()
    /// Les dictées faites depuis une connexion, tant que le total n'a pas dit de quel compte il s'agit.
    private(set) var newcomer: ProgressBatch?
    /// Ce que ce Mac garde pour les autres comptes connectés ici avant : envoyé quand chacun revient.
    private(set) var aside: [UUID: ProgressAccount] = [:]
    /// L'empreinte du numéro du matériel de ce Mac, pour reconnaître une copie.
    private(set) var machine: MachineMark?

    public init() {}

    /// Le fichier d'avant les comptes.
    public init(legacy: ProgressSnapshot) {
        held.open = ProgressBatch(legacy: legacy)
    }

    public var state: State {
        if owner == .nobody { return .neverSent }
        if held.erasing { return .erased }
        return held.hasUnsent || newcomer?.isEmpty == false ? .waitingForTheNetwork : .upToDate
    }

    /// `lastAttempt` : le dernier envoi tenté depuis le lancement.
    public func sendDue(lastAttempt: Date?, now: Date) -> Bool {
        guard state != .upToDate else { return false }
        return lastAttempt.map { now.timeIntervalSince($0) >= Self.sendInterval } ?? true
    }

    // MARK: - Connexion

    /// Une connexion vient de s'ouvrir, peut-être à un autre compte : ce qui se dicte ensuite attend le total, qui dit
    /// lequel. Une progression jamais envoyée n'attend pas : elle va au premier compte, quel qu'il soit.
    public mutating func sessionOpened() {
        guard owner != .nobody, newcomer == nil else { return }
        newcomer = ProgressBatch(epoch: nil)
    }

    // MARK: - Dictées

    /// Ce qu'une dictée a changé, pour célébrer au bon moment.
    public struct Change: Equatable, Sendable {
        public let newAchievements: [Achievement]
        public let goalJustReached: Bool
        public let levelUp: Bool
    }

    /// Ce que les écrans montrent : le dernier total et ce qui n'est pas encore envoyé.
    public func view(calendar: Calendar) -> ProgressView {
        ProgressView(total: held.total, batches: held.batches + (newcomer.map { [$0] } ?? []), calendar: calendar)
    }

    /// Compte une dictée. `app` : son nom, gardé sur ce Mac jusqu'à l'envoi, qui ne le fait partir qu'en empreinte.
    /// Les badges, le niveau et l'objectif se mesurent sur le total : un badge déjà au total n'est jamais regagné.
    @discardableResult
    public mutating func record(words: Int, app: String?, style: AppStyle, at date: Date, calendar: Calendar,
                                goal: Int = DailyGoal.defaultTarget) -> Change {
        let before = view(calendar: calendar)
        let day = DayKey(date, calendar: calendar)
        if newcomer != nil {
            newcomer?.add(words: words, app: app.flatMap { $0.isEmpty ? nil : $0 }, style: style, day: day)
        } else {
            held.open.add(words: words, app: app.flatMap { $0.isEmpty || held.sentApps.contains($0) ? nil : $0 },
                          style: style, day: day)
        }
        let after = view(calendar: calendar)
        let streak = after.streak(now: date, calendar: calendar)
        let hour = calendar.component(.hour, from: date)
        let earned = Achievement.allCases.filter {
            after.unlocked[$0] == nil && $0.isEarned(by: after, streak: streak, dictationHour: hour)
        }
        earned.forEach { badge in
            if newcomer != nil { newcomer?.earn(badge, at: date) } else { held.open.earn(badge, at: date) }
        }
        let reached = { (progress: ProgressView) in
            DailyGoal(wordsToday: progress.wordsToday(now: date, calendar: calendar), target: goal).isReached
        }
        return Change(newAchievements: earned,
                      goalJustReached: !reached(before) && reached(after),
                      levelUp: Level(totalWords: after.words).number > Level(totalWords: before.words).number)
    }

    // MARK: - Réponses du serveur

    /// Le total du compte connecté (`GET`, ou la réponse à un lot). Le premier compte qui le lit prend la progression
    /// jamais envoyée ; un autre compte que celui de ce Mac met la sienne de côté, et retrouve celle gardée pour lui.
    /// Arriver ne fait rien célébrer : seule une dictée le fait.
    public mutating func received(_ total: ProgressTotal) {
        switch owner {
        case .nobody:
            owner = .account(total.account)
        case .account(let current) where current != total.account:
            aside[current] = held
            held = aside.removeValue(forKey: total.account) ?? ProgressAccount()
            owner = .account(total.account)
        case .account:
            break
        }
        if let newcomer, !newcomer.isEmpty { held.sealed.append(newcomer) }
        newcomer = nil
        held.take(total)
    }

    /// Le serveur a refusé un lot fait avant la dernière remise à zéro du compte, faite sur un autre Mac : ce Mac vide son
    /// lot et le total gardé, et prend le numéro du compte.
    public mutating func refused(epoch: Int) {
        held.empty(at: epoch)
    }

    /// Le total du compte est effacé sur le serveur : ce qui s'est dicté ici depuis la remise à zéro compte avec le
    /// nouveau numéro.
    public mutating func erased(epoch: Int) {
        held.erasing = false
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

    /// Connecté : tout se vide ici tout de suite, et le total du compte est effacé sur le serveur avant tout envoi,
    /// maintenant ou à la prochaine connexion. Une progression jamais envoyée n'a rien à effacer ailleurs.
    public mutating func eraseEverywhere() {
        eraseHere()
        held.erasing = held.server != nil
    }

    /// Sans connexion : ce Mac seul. Le compte garde son total, retrouvé à la prochaine connexion.
    public mutating func eraseHere() {
        newcomer = nil
        held.empty(at: held.server?.epoch)
    }

    // MARK: - Mac copié

    /// Au lancement. `number` : le numéro du matériel, nil s'il ne se lit pas ; `salt` : tiré au hasard, pour une
    /// nouvelle empreinte. Un autre numéro que celui gardé : ce fichier a été copié d'un autre Mac (assistant de
    /// migration, Time Machine), qui enverra lui-même les lots qu'il porte ; ils sont oubliés ici, les totaux restent.
    @discardableResult
    public mutating func checkMachine(number: String?, salt: Data) -> MachineCheck {
        guard let number else { return .unknown }
        guard let machine else {
            machine = MachineMark(number: number, salt: salt)
            return .firstSeen
        }
        if machine.isOf(number) { return .same }
        newcomer = nil
        held.dropBatches()
        for account in aside.keys { aside[account]?.dropBatches() }
        self.machine = MachineMark(number: number, salt: salt)
        return .copied
    }

    // MARK: - Le prochain appel

    /// Lire le total tant que le compte, son sel ou son total ne sont pas connus ; sinon envoyer le prochain lot. Le lot
    /// ouvert n'est fermé qu'une fois les lots déjà fermés comptés.
    public mutating func nextStep() -> ProgressSyncStep {
        guard owner != .nobody, newcomer == nil, let server = held.server else { return .read }
        if held.erasing { return .erase(epoch: server.epoch) }
        if held.sealed.isEmpty { held.seal() }
        if let batch = held.sealed.first { return .send(batch.body(epoch: batch.epoch ?? server.epoch, salt: server.salt)) }
        return held.total == nil ? .read : .done
    }
}

/// Ce que `ProgressSync` doit faire ensuite.
public enum ProgressSyncStep: Equatable, Sendable {
    /// `GET /v1/me/progress`.
    case read
    /// `DELETE /v1/me/progress`, depuis ce numéro.
    case erase(epoch: Int)
    /// `POST /v1/me/progress/batches`.
    case send(ProgressBatchBody)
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
    /// Remis à zéro ici : le total du compte est à effacer sur le serveur, avant tout lot.
    var erasing = false

    var hasUnsent: Bool { !sealed.isEmpty || !open.isEmpty }

    var batches: [ProgressBatch] { sealed + [open] }

    /// Un autre numéro que celui connu : le compte a été remis à zéro ailleurs, ce qui a été fait avant ne compte plus,
    /// et il n'y a plus rien à effacer.
    mutating func take(_ total: ProgressTotal) {
        if let server, server.epoch != total.epoch {
            sealed.removeAll { $0.epoch != nil }
            if open.epoch != nil { open = ProgressBatch(epoch: total.epoch) }
            sentApps = []
            erasing = false
        }
        server = Server(epoch: total.epoch, salt: total.salt)
        for index in sealed.indices where sealed[index].epoch == nil { sealed[index].epoch = total.epoch }
        if open.epoch == nil { open.epoch = total.epoch }
        self.total = erasing ? nil : total
    }

    /// Plus rien de gardé pour ce compte, sauf son numéro, s'il est connu, et son sel.
    mutating func empty(at epoch: Int?) {
        sealed = []
        open = ProgressBatch(epoch: epoch)
        sentApps = []
        total = nil
        erasing = false
        if let epoch { server?.epoch = epoch }
    }

    /// Tous les lots comptent avec ce numéro : ils ont été faits après la remise à zéro qui le donne.
    mutating func move(to epoch: Int) {
        server?.epoch = epoch
        for index in sealed.indices { sealed[index].epoch = epoch }
        open.epoch = epoch
    }

    /// Le total reste ; les lots partent.
    mutating func dropBatches() {
        sealed = []
        open = ProgressBatch(epoch: server?.epoch)
    }

    mutating func seal() {
        guard !open.isEmpty else { return }
        sealed += open.split()
        open = ProgressBatch(epoch: server?.epoch)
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
        case owner, held, newcomer, aside, machine
    }

    /// Un fichier d'avant les comptes n'a que la progression : elle devient le premier lot.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard container.contains(.held) else {
            self.init(legacy: try ProgressSnapshot(from: decoder))
            return
        }
        self.init()
        owner = try container.decode(Owner.self, forKey: .owner)
        held = try container.decode(ProgressAccount.self, forKey: .held)
        newcomer = try container.decodeIfPresent(ProgressBatch.self, forKey: .newcomer)
        aside = try container.decodeIfPresent([UUID: ProgressAccount].self, forKey: .aside) ?? [:]
        machine = try container.decodeIfPresent(MachineMark.self, forKey: .machine)
    }
}
