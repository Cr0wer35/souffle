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

    public init() {}

    /// Le fichier d'avant les comptes.
    public init(legacy: ProgressSnapshot) {
        held.open = ProgressBatch(legacy: legacy)
    }

    public var state: State {
        if owner == .nobody { return .neverSent }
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

    /// Le lot `id` est compté.
    public mutating func sent(_ id: UUID, total: ProgressTotal) {
        held.remove(id)
        received(total)
    }

    /// Le serveur dit le lot `id` mal formé : c'est un défaut de l'app, le renvoyer donnerait la même réponse.
    public mutating func rejected(_ id: UUID) {
        held.sealed.removeAll { $0.id == id }
    }

    // MARK: - Le prochain appel

    /// Lire le total tant que le compte, son sel ou son total ne sont pas connus ; sinon envoyer le prochain lot. Le lot
    /// ouvert n'est fermé qu'une fois les lots déjà fermés comptés.
    public mutating func nextStep() -> ProgressSyncStep {
        guard owner != .nobody, newcomer == nil, let server = held.server else { return .read }
        if held.sealed.isEmpty { held.seal() }
        if let batch = held.sealed.first { return .send(batch.body(epoch: batch.epoch ?? server.epoch, salt: server.salt)) }
        return held.total == nil ? .read : .done
    }
}

/// Ce que `ProgressSync` doit faire ensuite.
public enum ProgressSyncStep: Equatable, Sendable {
    /// `GET /v1/me/progress`.
    case read
    /// `POST /v1/me/progress/batches`.
    case send(ProgressBatchBody)
    case done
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

    var hasUnsent: Bool { !sealed.isEmpty || !open.isEmpty }

    var batches: [ProgressBatch] { sealed + [open] }

    mutating func take(_ total: ProgressTotal) {
        server = Server(epoch: total.epoch, salt: total.salt)
        stamp(total.epoch)
        self.total = total
    }

    /// Les lots ouverts avant que le numéro soit connu le prennent.
    private mutating func stamp(_ epoch: Int) {
        for index in sealed.indices where sealed[index].epoch == nil { sealed[index].epoch = epoch }
        if open.epoch == nil { open.epoch = epoch }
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
        case owner, held, newcomer, aside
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
    }
}
