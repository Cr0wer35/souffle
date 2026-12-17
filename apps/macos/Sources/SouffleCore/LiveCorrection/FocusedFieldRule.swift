/// Le champ focalisé peut-il être lu par la correction en direct ? Décidé sur ses attributs, avant de lire son texte.
public enum FocusedFieldRule {
    /// `kAXSecureTextFieldSubrole` et `kAXSearchFieldSubrole` (le cœur n'importe pas l'accessibilité).
    static let excludedSubroles: Set<String> = ["AXSecureTextField", "AXSearchField"]

    /// Ni champ mot de passe, ni champ de recherche, et un champ de l'app au premier plan : le focus peut être dans le
    /// panneau d'une autre app (gestionnaire de mots de passe), alors que les règles par app ont été vérifiées sur
    /// celle au premier plan.
    public static func allowsReading(subrole: String?, elementPID: Int32?, frontmostPID: Int32) -> Bool {
        guard elementPID == frontmostPID else { return false }
        return subrole.map { !excludedSubroles.contains($0) } ?? true
    }
}
