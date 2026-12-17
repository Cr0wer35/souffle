/// Avec quoi Souffle transcrit et met en forme : la session du compte, ou rien.
/// Le seul endroit qui le dit : dictée, mode commande, correction en direct, réunions et notes le lui demandent.
public enum ServiceAccess: Equatable, Sendable {
    /// Par le compte Souffle : jeton de transcription à usage unique, textes relayés.
    case souffle(session: String)
    /// Pas de session : rien ne peut partir.
    case missing

    /// Des clés API d'avant, encore dans le Trousseau, ne comptent pas.
    public init(_ bundle: APIKeyBundle) {
        self = bundle.session.map { .souffle(session: $0) } ?? .missing
    }

    /// De quoi dicter. C'est ce que regardent l'onboarding, le menu et le début d'une dictée.
    public var isReady: Bool { self != .missing }
}
