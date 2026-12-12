import Foundation

/// Niveau sonore tel que l'oreille le perçoit, entre 0 et 1.
public enum AudioLevel {
    /// -55 dBFS (silence d'une pièce) → 0, -10 dBFS (voix forte près du micro) → 1.
    public static func perceptual(rms: Float) -> Float {
        let decibels = 20 * log10(max(rms, 1e-6))
        return min(1, max(0, (decibels + 55) / 45))
    }
}

/// Lissage d'un niveau qui arrive par à-coups (une mesure toutes les ~20 ms) pour un affichage continu :
/// montée rapide, descente plus lente, comme un VU-mètre. Interroger `value(at:)` à chaque image.
public struct LevelEnvelope: Sendable {
    public var attack: Double
    public var release: Double

    private var from: Float = 0
    private var target: Float = 0
    private var changedAt: Double = 0
    private var duration: Double = 0.05

    public init(attack: Double = 0.05, release: Double = 0.2) {
        self.attack = attack
        self.release = release
    }

    /// Nouvelle mesure reçue à l'instant `time` (secondes, même horloge que `value(at:)`).
    public mutating func update(_ level: Float, at time: Double) {
        from = value(at: time)
        target = level
        changedAt = time
        duration = level > from ? attack : release
    }

    /// Niveau affiché à l'instant `time`, avec une courbe d'atténuation douce.
    public func value(at time: Double) -> Float {
        let progress = min(1, max(0, (time - changedAt) / duration))
        let eased = 1 - pow(1 - progress, 3)
        return from + (target - from) * Float(eased)
    }
}
