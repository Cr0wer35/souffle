/// Comment la correction en direct intervient : une façon par habitude (Mathis, 2026-12-12).
public enum CorrectionMode: String, CaseIterable, Sendable {
    /// Rien n'est lu ni envoyé avant un ⌥ droite tapé seul ; le paragraphe est alors corrigé en place.
    case onDemand
    /// Après une pause, les mots à corriger sont soulignés ; Tab ou ⌥ droite applique.
    case discreet
    /// Après une pause, le paragraphe corrigé s'affiche dans une carte près du curseur.
    case suggestion
    /// Ce qui est sûr se corrige seul à la fin d'une phrase (`CorrectionAutomatic`) ; le reste est souligné comme en
    /// `discreet`.
    case automatic

    public static let `default`: CorrectionMode = .discreet

    /// Lit une préférence enregistrée ; une valeur inconnue revient au mode par défaut.
    public init(storedValue: String?) {
        self = storedValue.flatMap(CorrectionMode.init(rawValue:)) ?? .default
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
