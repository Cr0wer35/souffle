/// La place que prend la languette pendant un enregistrement (Réglages › Réunions).
public enum RecordingTabSize: String, Sendable, CaseIterable {
    /// Une pastille : le point rouge et le temps. Elle s'ouvre au survol.
    case small
    case large
    /// Rien sur l'appel : il reste le point rouge de la barre des menus.
    case hidden
}

/// Ce que la languette montre. Un problème se voit toujours, quelle que soit la taille choisie : sans cela, on
/// croirait la réunion enregistrée.
public enum RecordingTabForm: Equatable, Sendable {
    case none
    case pill
    /// Ouverte, la mascotte et le temps ; `controls` : avec ses boutons.
    case open(controls: Bool)

    /// Où en est l'enregistrement.
    public enum Moment: Sendable, CaseIterable {
        case recording
        /// Une transcription se reconnecte.
        case reconnecting
        case paused
        /// La réunion s'écrit, ou vient d'être écrite.
        case ending
        /// « Votre réunion est terminée ? » attend une réponse.
        case asking
        /// Elle n'a pas pu l'être, ou l'enregistrement s'est arrêté seul.
        case trouble
    }

    /// `isAnnouncing` : les premières secondes de l'enregistrement, ou d'une coupure.
    /// `isWindowOpen` : la petite fenêtre de l'appel dit déjà tout.
    public static func make(_ moment: Moment, size: RecordingTabSize, isHovered: Bool, isAnnouncing: Bool,
                            isWindowOpen: Bool) -> RecordingTabForm {
        if moment == .trouble { return .open(controls: false) }
        if moment == .asking { return .open(controls: true) }
        if isWindowOpen { return .none }
        if moment == .reconnecting, isAnnouncing { return .open(controls: isHovered) }
        if size == .hidden { return .none }
        if moment == .ending { return .open(controls: false) }
        if isHovered { return .open(controls: true) }
        if size == .large || isAnnouncing { return .open(controls: moment == .paused) }
        return .pill
    }
}
