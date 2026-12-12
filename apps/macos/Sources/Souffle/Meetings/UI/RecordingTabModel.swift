import Observation

/// Ce que montre la languette d'enregistrement, posée sur le bord droit de l'écran pendant une réunion.
@MainActor
@Observable
final class RecordingTabModel {
    enum Phase: Equatable {
        case recording
        /// Une transcription se reconnecte ; le temps continue de courir.
        case reconnecting
        case paused
        /// Fin normale, montrée quelques secondes.
        case saved
        /// Fin sur un échec ; la réunion est gardée comme interrompue.
        case stopped(reason: String)
    }

    var phase: Phase = .recording
    /// Temps enregistré, pauses exclues.
    var recordedSeconds: Double = 0
    /// Le pointeur est sur la languette : « Pause » et « Arrêter » apparaissent.
    var isHovered = false

    var onPause: () -> Void = {}
    var onResume: () -> Void = {}
    var onStop: () -> Void = {}
}
