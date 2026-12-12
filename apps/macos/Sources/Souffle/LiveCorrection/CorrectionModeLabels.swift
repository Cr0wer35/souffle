import SouffleCore

/// Les mots de l'interface pour les modes de correction (menu, Plume › Correction).
extension CorrectionMode {
    /// Les modes proposés dans l'interface. « Automatique » n'y est pas tant qu'il ne fait rien de plus que
    /// « Discrète » : on n'affiche rien qui ne fait pas ce qu'il annonce.
    static let offered: [CorrectionMode] = [.onDemand, .discreet, .suggestion]

    var title: String {
        switch self {
        case .onDemand: "Sur demande"
        case .discreet: "Discrète"
        case .suggestion: "Suggestion"
        case .automatic: "Automatique"
        }
    }

    /// Une ligne, vraie aujourd'hui : « Automatique » fait comme « Discrète » tant que son tri n'existe pas.
    func detail(gesture: CorrectionGesture) -> String {
        switch self {
        case .onDemand: "Rien n’est lu avant \(gesture.label)."
        case .discreet: "Fautes soulignées, Tab corrige."
        case .suggestion: "Le paragraphe corrigé près du curseur."
        case .automatic: "Pour l’instant, comme Discrète."
        }
    }
}

extension AppChoice {
    var title: String {
        switch self {
        case .never: "Jamais"
        case .mode(let mode): mode.title
        }
    }

    static let all: [AppChoice] = CorrectionMode.offered.map(AppChoice.mode) + [.never]
}
