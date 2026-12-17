/// La touche de correction, au choix : une touche de droite tapée seule (observée, jamais avalée) ou une combinaison
/// déclarée à macOS. Jamais la touche de dictée : un appui court sur celle-ci commence une dictée.
public enum CorrectionGesture: Sendable, Hashable, Codable {
    case rightOption
    case rightCommand
    case combination(KeyCombination)

    /// Les touches proposées telles quelles.
    public static let singleKeys: [CorrectionGesture] = [.rightOption, .rightCommand]

    /// Celle qui sert : la choisie (⌥ droite sans choix), ou l'autre touche de droite si elle dicte.
    public static func used(chosen: CorrectionGesture?, dictationKey: DictationKey) -> CorrectionGesture {
        let chosen = chosen ?? .rightOption
        guard chosen.singleKey == dictationKey else { return chosen }
        return dictationKey == .rightOption ? .rightCommand : .rightOption
    }

    /// nil pour une combinaison : aucun événement ne la cherche.
    public var keyCode: UInt16? { singleKey?.keyCode }

    /// Nom dans l'interface, avec une espace insécable.
    public var label: String {
        switch self {
        case .rightOption: DictationKey.rightOption.label
        case .rightCommand: DictationKey.rightCommand.label
        case .combination(let keys): keys.label
        }
    }

    public var combination: KeyCombination? {
        if case .combination(let keys) = self { keys } else { nil }
    }

    /// La touche de droite est enfoncée, d'après les drapeaux d'un événement flagsChanged.
    public func isDown(modifierRawValue: UInt) -> Bool {
        singleKey?.isDown(modifierRawValue: modifierRawValue) ?? false
    }

    /// Même touche physique que la touche de dictée du même nom : son code, son nom et son décodage.
    private var singleKey: DictationKey? {
        switch self {
        case .rightOption: .rightOption
        case .rightCommand: .rightCommand
        case .combination: nil
        }
    }
}
