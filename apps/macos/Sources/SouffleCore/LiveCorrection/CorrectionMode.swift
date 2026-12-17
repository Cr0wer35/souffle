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

    /// Mathis, 2026-12-14 : on voit tout de suite ce que Souffle propose.
    public static let `default`: CorrectionMode = .suggestion

    /// Les modes proposés dans l'interface. « Automatique » n'y revient qu'après ses contrôles en direct (relecture
    /// du 2026-12-12) : son code et ses tests restent.
    public static let offered: [CorrectionMode] = [.onDemand, .discreet, .suggestion]

    /// Lit une préférence enregistrée ; une valeur inconnue revient au mode par défaut.
    public init(storedValue: String?) {
        self = storedValue.flatMap(CorrectionMode.init(offeredValue:)) ?? .default
    }

    /// Un mode enregistré mais pas proposé se lit comme le mode par défaut : jamais de menu vide, et rien ne tourne
    /// qu'on ne peut pas choisir.
    init?(offeredValue: String) {
        guard let mode = CorrectionMode(rawValue: offeredValue) else { return nil }
        self = Self.offered.contains(mode) ? mode : .default
    }

    /// Le mode attend-il une pause de frappe pour lire le champ ? Sinon, seul le geste le déclenche.
    public var readsAfterPause: Bool {
        self != .onDemand
    }

    /// Les soulignements se placent après coup (une lecture d'accessibilité) : la suggestion n'est acceptable qu'une
    /// fois à l'écran.
    public var showsAfterPlacement: Bool {
        self == .discreet || self == .automatic
    }
}
