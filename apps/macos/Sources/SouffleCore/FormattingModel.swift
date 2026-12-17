/// Modèle Claude qui met en forme la transcription.
public enum FormattingModel: String, CaseIterable, Sendable {
    /// Rapide : la mise en forme d'une dictée est une réécriture courte.
    case fast = "claude-haiku-5-5"
    /// Plus soigné, plus lent ; écrit aussi les comptes rendus. Opus faisait jeu égal pour le double du prix (2026-12-14,
    /// `scripts/meeting-claude`, trois enregistrements).
    case careful = "claude-sonnet-5-5"

    /// « Soignée » quand c'était Opus : le choix reste.
    private static let formerCareful = "claude-opus-5-5"

    public static let `default`: FormattingModel = .fast

    /// Lit une préférence enregistrée ; une valeur inconnue revient au modèle par défaut.
    public init(storedValue: String?) {
        self = storedValue == Self.formerCareful ? .careful : storedValue.flatMap(FormattingModel.init(rawValue:)) ?? .default
    }

    /// Haiku n'a pas de repli côté serveur en cas de refus : le champ `fallbacks` y renvoie une erreur 400.
    public var acceptsServerFallback: Bool {
        self == .careful
    }

    /// Haiku accepte de ne pas réfléchir avant de répondre (effort bas) : pour réécrire une phrase dictée,
    /// la réflexion coûte du temps sans gain visible. Sonnet refuse de la couper.
    public var allowsDisablingThinking: Bool {
        self == .fast
    }

    /// Le plus de jetons que le relais de Souffle accepte en réponse (`apps/api/src/relay/allowlist.rs`) ; au-delà, il
    /// refuse la requête.
    var maximumTokens: Int {
        switch self {
        case .fast: 8_000
        case .careful: 16_000
        }
    }

    public var label: String {
        switch self {
        case .fast: "Rapide"
        case .careful: "Soignée"
        }
    }
}
