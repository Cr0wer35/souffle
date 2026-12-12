import Foundation

/// Reconnaît une capture du son du Mac refusée : un tap sans permission livre des zéros exacts au lieu d'une erreur
/// (T2). Des zéros seuls ne suffisent pas (personne ne parle) ; des zéros pendant 5 s alors qu'une autre app joue
/// du son, si. Signale une seule fois. Temps en secondes monotones.
public struct SilentCaptureDetector: Sendable {
    public static let window: Double = 5

    private var silentSince: Double?
    private var reported = false

    public init() {}

    /// À chaque morceau capturé. Vrai la première fois que la condition tient depuis `window` secondes.
    public mutating func observe(chunkIsSilent: Bool, othersPlaying: Bool, at seconds: Double) -> Bool {
        guard !reported else { return false }
        guard chunkIsSilent, othersPlaying else {
            silentSince = nil
            return false
        }
        let since = silentSince ?? seconds
        silentSince = since
        guard seconds - since >= Self.window else { return false }
        reported = true
        return true
    }
}
