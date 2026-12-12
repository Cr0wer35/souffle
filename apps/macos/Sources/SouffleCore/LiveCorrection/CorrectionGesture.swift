/// La touche tapée seule qui corrige sans interception (observée, jamais avalée). Jamais la touche de dictée : un
/// appui court sur celle-ci commence une dictée.
public enum CorrectionGesture: Sendable, Equatable {
    case rightOption
    case rightCommand

    /// ⌥ droite, sauf quand c'est la touche de dictée : alors ⌘ droite.
    public static func `for`(dictationKey: DictationKey) -> CorrectionGesture {
        dictationKey == .rightOption ? .rightCommand : .rightOption
    }

    public var keyCode: UInt16 { key.keyCode }

    /// Nom de la touche dans l'interface, avec une espace insécable.
    public var label: String { key.label }

    /// La touche de droite est enfoncée, d'après les drapeaux d'un événement flagsChanged.
    public func isDown(modifierRawValue: UInt) -> Bool {
        key.isDown(modifierRawValue: modifierRawValue)
    }

    /// Même touche physique que la touche de dictée du même nom : son code, son nom et son décodage.
    private var key: DictationKey {
        switch self {
        case .rightOption: .rightOption
        case .rightCommand: .rightCommand
        }
    }
}
