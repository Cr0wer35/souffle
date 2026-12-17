/// Le serveur de transcription répond-il aux pings ? On compte dessus dès le départ, pour voir un réseau muet ; s'il se
/// révèle qu'il n'y répond jamais, son silence ne veut rien dire et ce qui est envoyé est tenu pour reçu.
public struct PongHabit: Sendable {
    private static let silencesToGiveUp = 2

    private var hasAnswered = false
    private var silences = 0
    private var lastSilenceAt = -Double.infinity

    public init() {}

    public var isExpected: Bool { hasAnswered || silences < Self.silencesToGiveUp }

    public mutating func answered() { hasAnswered = true }

    /// Une session s'est ouverte puis tue sans avoir répondu une seule fois. Deux sessions tombées ensemble ne comptent
    /// qu'une fois : c'est le même réseau.
    public mutating func silence(openedAt: Double, at: Double) {
        guard openedAt > lastSilenceAt else { return }
        silences += 1
        lastSilenceAt = at
    }

    /// Le serveur a parlé bien après un ping resté sans réponse.
    public mutating func spokeWithoutAnswering() { silences = Self.silencesToGiveUp }
}

/// L'attente entre deux essais de connexion, en secondes.
public struct RetryPace: Sendable {
    private static let quickAttempts = 8
    private static let longest = 8
    /// L'essai où l'attente atteint `longest`.
    private static let spacedAttempt = 3
    /// Chaque essai qui consomme un jeton en prend un à la journée, dictée comprise : une longue panne ne la vide pas.
    private static let longestWithToken = 30

    private var attempts = 0

    public init() {}

    /// La connexion s'est ouverte, sans tenir : ni une panne, ni un réseau sûr. Les essais restent espacés, sans dépasser
    /// l'audio gardé pour une reprise.
    public mutating func brieflyOpened() { attempts = min(attempts, Self.spacedAttempt) }

    /// `hurried` : l'audio est fini, et la session suivante du même flux attend peut-être son tour.
    public mutating func next(usesToken: Bool, hurried: Bool) -> Int {
        defer { attempts += 1 }
        guard attempts >= Self.quickAttempts else { return hurried ? 1 : min(1 << attempts, Self.longest) }
        return usesToken ? Self.longestWithToken : Self.longest
    }
}
