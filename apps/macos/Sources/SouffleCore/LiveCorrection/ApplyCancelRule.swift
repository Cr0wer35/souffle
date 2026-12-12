/// Pendant qu'une correction s'applique, faut-il l'annuler ? Toute touche qui atteint l'app l'annule, Tab compris, et
/// rien n'est collé ailleurs que dans le champ lu (relecture du 2026-12-12).
public enum ApplyCancelRule {
    /// Un Tab simple vu par l'observateur passif a-t-il atteint l'app ? Non seulement si le tap pouvait l'avaler
    /// (`swallowable` : un tap existe et ce n'est pas une répétition) et qu'il était armé à cet instant. Instants en
    /// secondes depuis le démarrage, l'horloge de `NSEvent.timestamp`.
    public static func plainTabReachedApp(at time: Double, swallowable: Bool, armedUntil: Double) -> Bool {
        !swallowable || time >= armedUntil
    }

    /// Juste avant Cmd+V : annuler si le champ qui a le focus n'est plus celui qui a été lu, s'il est un champ mot de
    /// passe ou de recherche, ou si la saisie sécurisée est active.
    public static func cancelsBeforePaste(focusIsReadField: Bool, subrole: String?, secureInput: Bool) -> Bool {
        !focusIsReadField || secureInput || subrole.map(FocusedFieldRule.excludedSubroles.contains) ?? false
    }
}
