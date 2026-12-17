/// Quand couper la réflexion de Claude, et quand réessayer avec elle. L'état « l'API l'a déjà refusé » est tenu par
/// l'appelant pour tout le processus.
public enum AnthropicThinking {
    /// Couper la réflexion si le modèle l'accepte (effort bas) et que l'API ne l'a pas déjà refusé.
    public static func disablesThinking(model: FormattingModel, refusedBefore: Bool) -> Bool {
        model.allowsDisablingThinking && !refusedBefore
    }

    /// Filet de sécurité : la requête avait coupé la réflexion et l'API l'a refusé pour cette raison. On réessaie une
    /// fois avec la réflexion, et l'appelant ne la coupe plus jusqu'au prochain lancement.
    public static func retriesWithThinking(after error: AnthropicError, disabledThinking: Bool) -> Bool {
        disabledThinking && error.mentionsThinking
    }
}
