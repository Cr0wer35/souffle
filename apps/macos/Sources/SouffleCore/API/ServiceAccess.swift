/// Avec quoi Souffle transcrit et met en forme : les clés de l'utilisateur, ou notre serveur avec sa session.
/// Le seul endroit qui choisit : dictée, mode commande, correction en direct, réunions et notes le lui demandent.
public enum ServiceAccess: Equatable, Sendable {
    /// Directement chez ElevenLabs et Anthropic, sans passer par nos serveurs.
    case ownKeys(transcription: String, anthropic: String)
    /// Par le compte Souffle : jeton de transcription à usage unique, textes relayés.
    case souffle(session: String)
    /// Ni les deux clés, ni une session : rien ne peut partir.
    case missing

    /// Les clés de l'utilisateur gagnent quand elles sont toutes les deux là ; une seule ne se mélange jamais à la
    /// session.
    public init(_ bundle: APIKeyBundle) {
        if let transcription = bundle[APIKeyKind.transcription.rawValue], let anthropic = bundle[APIKeyKind.anthropic.rawValue] {
            self = .ownKeys(transcription: transcription, anthropic: anthropic)
        } else if let session = bundle.session {
            self = .souffle(session: session)
        } else {
            self = .missing
        }
    }

    /// De quoi dicter. C'est ce que regardent l'onboarding, le menu et le début d'une dictée.
    public var isReady: Bool { self != .missing }
}
