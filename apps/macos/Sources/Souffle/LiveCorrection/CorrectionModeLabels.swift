import SouffleCore

/// Les mots de l'interface pour les modes de correction (menu, Réglages › Correction).
extension CorrectionMode {
    var title: String {
        switch self {
        case .onDemand: "Sur demande"
        case .discreet: "Discrète"
        case .suggestion: "Suggestion"
        case .automatic: "Automatique"
        }
    }

    /// Ce que vous voyez, et ce que vous faites.
    func detail(gesture: CorrectionGesture) -> String {
        switch self {
        case .onDemand: "Rien ne s’affiche. \(gesture.label) corrige le paragraphe."
        case .discreet: "Les fautes sont soulignées. Tab les corrige."
        case .suggestion: "Le paragraphe corrigé s’affiche à côté. Tab l’accepte."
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

    static let all: [AppChoice] = CorrectionMode.offered.map(AppChoice.mode) + [.never]
}
