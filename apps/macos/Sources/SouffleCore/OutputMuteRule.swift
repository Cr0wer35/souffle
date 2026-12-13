/// Ce qu'une sortie audio laisse régler, et où elle en est. nil : ce réglage n'existe pas sur cet appareil.
public struct OutputControls: Equatable, Sendable {
    public var isMuted: Bool?
    public var volume: Float?

    public init(isMuted: Bool?, volume: Float?) {
        self.isMuted = isMuted
        self.volume = volume
    }
}

/// Comment Souffle a coupé une sortie : de quoi la rendre comme elle était.
public enum OutputCut: Equatable, Sendable, Codable {
    case mute
    case volume(was: Float)
}

/// Le son se coupe pendant la dictée : quoi couper, et quoi rendre ensuite.
public enum OutputMuteRule {
    /// En dessous, rien ne s'entend : un appareil peut arrondir le 0 qu'on lui demande.
    private static let silence: Float = 0.01

    /// Un son rallumé moins longtemps, en secondes, est un sursaut de l'appareil : pour recouper le son, il faut d'abord
    /// l'avoir entendu revenir.
    public static let heardLongEnough = 0.3

    /// nil : rien à couper (déjà silencieux), ou rien de réglable (certaines sorties USB et HDMI).
    public static func cut(_ controls: OutputControls) -> OutputCut? {
        if controls.isMuted == true || isSilent(controls.volume) { return nil }
        if controls.isMuted != nil { return .mute }
        return controls.volume.map { .volume(was: $0) }
    }

    public enum GiveBack: Equatable, Sendable {
        case giveBack
        /// Le son est allumé : rien à rendre (`OutputMuteKeeper` dit si c'est le choix de l'utilisateur).
        case leave
        /// L'appareil ne répond pas : ne rien conclure, réessayer.
        case unreadable
    }

    public static func giveBack(_ cut: OutputCut, now: OutputControls) -> GiveBack {
        switch cut {
        case .mute: now.isMuted.map { $0 ? .giveBack : .leave } ?? .unreadable
        case .volume: now.volume == nil ? .unreadable : isSilent(now.volume) ? .giveBack : .leave
        }
    }

    private static func isSilent(_ volume: Float?) -> Bool {
        volume.map { $0 <= silence } ?? false
    }
}
