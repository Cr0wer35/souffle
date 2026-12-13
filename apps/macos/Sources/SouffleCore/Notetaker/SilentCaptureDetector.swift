import Foundation

/// Reconnaît une capture du son du Mac refusée : un tap sans permission livre des zéros exacts au lieu d'une erreur
/// (T2). Des zéros seuls ne suffisent pas (personne ne parle) ; des zéros pendant 5 s alors qu'une autre app joue
/// du son, si. Un seul morceau qui n'est pas nul prouve la permission : plus rien n'est signalé ensuite, même si
/// l'appel garde sa sortie ouverte sur un silence. Signale une seule fois. Temps en secondes monotones.
public struct SilentCaptureDetector: Sendable {
    public static let window: Double = 5

    private var silentSince: Double?
    /// Signalé, ou permission prouvée.
    private var settled = false

    public init() {}

    /// À chaque morceau capturé. Vrai la première fois que la condition tient depuis `window` secondes.
    public mutating func observe(chunkIsSilent: Bool, othersPlaying: Bool, at seconds: Double) -> Bool {
        guard !settled else { return false }
        guard chunkIsSilent else {
            settled = true
            return false
        }
        guard othersPlaying else {
            silentSince = nil
            return false
        }
        let since = silentSince ?? seconds
        silentSince = since
        guard seconds - since >= Self.window else { return false }
        settled = true
        return true
    }
}
