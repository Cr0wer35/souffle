import Foundation
import Observation
import SouffleCore

@MainActor
@Observable
final class PillModel {
    enum Phase: Equatable {
        case hidden
        /// `command` : fn + ctrl, la parole est une consigne (réécrire la sélection, écrire à la place).
        case listening(handsFree: Bool, command: Bool = false)
        case processing
        case inserted(words: Int)
        case warning(String)
    }

    var phase: Phase = .hidden {
        didSet {
            if phase == .processing, oldValue != .processing { processingStartedAt = Self.now }
            if case .inserted = phase, oldValue != phase { insertedAt = Self.now }
        }
    }

    // Lu à chaque image par l'onde, sans passer par l'observation : sinon chaque mesure du micro
    // (≈ 50 par seconde) redéclencherait le calcul de toute la vue.
    @ObservationIgnored private var envelope = LevelEnvelope()
    @ObservationIgnored private(set) var peakLevel: Float = 0
    @ObservationIgnored private(set) var processingStartedAt: Double = 0
    /// Instant du collage : la mascotte saute à partir de là.
    @ObservationIgnored private(set) var insertedAt: Double = 0

    /// Horloge commune à la mesure et à l'affichage.
    static var now: Double { ProcessInfo.processInfo.systemUptime }

    func push(level: Float) {
        envelope.update(level, at: Self.now)
        peakLevel = max(peakLevel, level)
    }

    func displayLevel(at time: Double) -> Float {
        envelope.value(at: time)
    }

    func resetLevels() {
        envelope = LevelEnvelope()
        peakLevel = 0
    }
}
