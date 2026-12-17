/// Avec quoi Souffle transcrit et met en forme : les clés de l'utilisateur, ou notre serveur avec sa session.
/// Le seul endroit qui choisit : dictée, mode commande, correction en direct, réunions et notes le lui demandent.
public enum ServiceAccess: Equatable, Sendable {
    /// Directement chez ElevenLabs et Anthropic, sans passer par nos serveurs.
    case ownKeys(transcription: String, anthropic: String)
    /// Par le compte Souffle : jeton de transcription à usage unique, textes relayés.
    case souffle(session: String)
    /// Ni les deux clés, ni une session : rien ne peut partir.
    case missing

    /// La session, une fois que rien n'attend de réponse : qui avait ses deux clés s'est entendu dire que ses textes ne passaient
    /// pas par nos serveurs, et rien n'y va avant son accord, connecté ou non.
    public init(_ bundle: APIKeyBundle, keysAnswer: KeysAnswer?) {
        if !bundle.awaitsAnswer(keysAnswer), let session = bundle.session {
            self = .souffle(session: session)
        } else {
            self = .missing
        }
    }

    /// De quoi dicter. C'est ce que regardent l'onboarding, le menu et le début d'une dictée.
    public var isReady: Bool { self != .missing }
}
