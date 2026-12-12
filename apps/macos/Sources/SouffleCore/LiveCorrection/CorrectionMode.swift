/// Comment la correction en direct intervient : une façon par habitude (Mathis, 2026-12-12).
public enum CorrectionMode: String, CaseIterable, Sendable {
    /// Rien n'est lu ni envoyé avant un ⌥ droite tapé seul ; le paragraphe est alors corrigé en place.
    case onDemand
    /// Après une pause, les mots à corriger sont soulignés ; Tab ou ⌥ droite applique.
    case discreet
    /// Après une pause, le paragraphe corrigé s'affiche dans une carte près du curseur.
    case suggestion
    /// Ce qui est sûr se corrige seul (phase 6) ; d'ici là, se comporte comme `discreet`.
    case automatic

    public static let `default`: CorrectionMode = .discreet

    /// Les modes proposés dans l'interface. « Automatique » n'y est pas tant qu'il ne fait rien de plus que
    /// « Discrète » : on n'affiche rien qui ne fait pas ce qu'il annonce.
    public static let offered: [CorrectionMode] = [.onDemand, .discreet, .suggestion]

    /// Lit une préférence enregistrée ; une valeur inconnue revient au mode par défaut.
    public init(storedValue: String?) {
        self = storedValue.flatMap(CorrectionMode.init(offeredValue:)) ?? .default
    }

    /// Un mode enregistré mais plus proposé se lit comme le mode par défaut : jamais de menu vide.
    init?(offeredValue: String) {
        guard let mode = CorrectionMode(rawValue: offeredValue) else { return nil }
        self = Self.offered.contains(mode) ? mode : .default
    }

    /// Le mode attend-il une pause de frappe pour lire le champ ? Sinon, seul le geste le déclenche.
    var readsAfterPause: Bool {
        self != .onDemand
    }

    /// Les soulignements se placent après coup (une lecture d'accessibilité) : la suggestion n'est acceptable qu'une
    /// fois à l'écran.
    public var showsAfterPlacement: Bool {
        self == .discreet || self == .automatic
    }
}
