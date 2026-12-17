import Foundation

/// Place l'audio d'une source sur l'horloge de la réunion.
///
/// Une session de transcription date ses mots depuis son premier audio : ces positions valent dans la réunion tant
/// que l'audio n'a pas de trou. Une capture relancée (AirPods branchés, T10 ; micro changé) en laisse un, que les
/// positions ne montrent pas. On le reconnaît à l'audio qui arrive en retard sur l'horloge : la source repart alors
/// sur une nouvelle session, ancrée au début du morceau qui suit le trou, et le trou est inscrit (sans envoyer de
/// silence, facturé). Un retard sous le seuil (gigue de livraison, dérive de l'horloge audio) reste dans la session.
public struct AudioTimeline: Equatable, Sendable {
    public enum Placement: Equatable, Sendable {
        /// Premier morceau : la session commence à `anchorMs`, dans le temps de la réunion.
        case start(anchorMs: Int)
        /// Suite sans trou : même session.
        case same
        /// Rien de capté de `fromMs` à `toMs` : la session en cours se ferme, une nouvelle commence à `toMs` avec ce
        /// morceau.
        case afterHole(fromMs: Int, toMs: Int)
    }

    /// Au-delà, un retard est un trou. Bien au-dessus de la gigue des morceaux (20 à 100 ms) et de la dérive d'une
    /// horloge audio sur une heure (quelques centaines de ms au pire).
    public static let holeThresholdMs = 1_000

    private var anchorMs: Int?
    private var receivedBytes = 0
    /// Quand le dernier morceau est arrivé ; nil si rien n'a été capté.
    public private(set) var lastArrivalMs: Int?

    public init() {}

    /// `bytes` : taille du morceau (PCM 16 kHz mono 16 bits) ; `arrivedAtMs` : son arrivée, dans le temps de la
    /// réunion. Le morceau est compté comme capté juste avant son arrivée.
    public mutating func place(bytes: Int, arrivedAtMs: Int) -> Placement {
        lastArrivalMs = arrivedAtMs
        let startMs = arrivedAtMs - bytes / ReplayBuffer.bytesPerMillisecond
        guard let anchorMs else {
            begin(at: startMs, bytes: bytes)
            return .start(anchorMs: startMs)
        }
        let expectedMs = anchorMs + receivedBytes / ReplayBuffer.bytesPerMillisecond
        guard startMs - expectedMs > Self.holeThresholdMs else {
            receivedBytes += bytes
            return .same
        }
        begin(at: startMs, bytes: bytes)
        return .afterHole(fromMs: expectedMs, toMs: startMs)
    }

    private mutating func begin(at startMs: Int, bytes: Int) {
        anchorMs = startMs
        receivedBytes = bytes
    }
}
