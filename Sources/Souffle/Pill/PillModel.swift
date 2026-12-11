import Observation

@MainActor
@Observable
final class PillModel {
    enum Phase: Equatable {
        case hidden
        case listening(handsFree: Bool)
        case processing
        case inserted(words: Int)
        case warning(String)
    }

    static let barCount = 16

    var phase: Phase = .hidden
    /// Derniers niveaux du micro, du plus ancien au plus récent, entre 0 et 1.
    private(set) var levels = [Float](repeating: 0, count: barCount)

    func push(level: Float) {
        levels.removeFirst()
        levels.append(level)
    }

    func resetLevels() {
        levels = [Float](repeating: 0, count: Self.barCount)
    }
}
