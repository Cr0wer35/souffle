import SouffleCore

/// Les mots de l'interface pour les modes de correction (menu, Plume › Correction).
extension CorrectionMode {
    var title: String {
        switch self {
        case .onDemand: "Sur demande"
        case .discreet: "Discrète"
        case .suggestion: "Suggestion"
        case .automatic: "Automatique"
        }
    }

    /// Une ligne, vraie : ce que le mode fait.
    func detail(gesture: CorrectionGesture) -> String {
        switch self {
        case .onDemand: "Rien n’est lu avant \(gesture.label)."
        case .discreet: "Fautes soulignées, Tab corrige."
        case .suggestion: "Le paragraphe corrigé près du curseur."
        case .automatic: "Fautes sûres corrigées seules, ⌘Z rend votre texte."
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

    static let all: [AppChoice] = CorrectionMode.allCases.map(AppChoice.mode) + [.never]
}
