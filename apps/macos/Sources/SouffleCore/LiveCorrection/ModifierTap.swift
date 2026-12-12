/// Geste d'acceptation sans interception : une touche modificatrice (⌥ droite par défaut) pressée puis relâchée seule.
/// Observé passivement : la touche ne produit rien dans l'app. Un raccourci (⌥ + lettre, ⌥ + ⇧) n'est jamais un geste.
public struct ModifierTap: Sendable {
    /// `kVK_RightOption`.
    public static let rightOption: UInt16 = 0x3D

    private let keyCode: UInt16
    private let maxDuration: Double
    private var pressedAt: Double?

    public init(keyCode: UInt16 = ModifierTap.rightOption, maxDuration: Double = 0.3) {
        self.keyCode = keyCode
        self.maxDuration = maxDuration
    }

    /// Une touche modificatrice change d'état. Vrai quand le geste est complet.
    public mutating func modifier(keyCode: UInt16, isDown: Bool, at time: Double) -> Bool {
        guard keyCode == self.keyCode else {
            pressedAt = nil // un autre modificateur entre-temps : c'est un raccourci
            return false
        }
        if isDown {
            pressedAt = time
            return false
        }
        defer { pressedAt = nil }
        guard let pressedAt else { return false }
        return time - pressedAt <= maxDuration
    }

    /// Une autre touche est pressée pendant l'appui : c'est un raccourci, pas un geste.
    public mutating func otherKey() {
        pressedAt = nil
    }
}
