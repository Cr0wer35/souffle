import Observation
import SouffleCore

/// Ce que montre le bord droit de l'écran : la carte « Prendre des notes ? » au début d'un appel, puis la languette
/// d'enregistrement pendant la réunion, au même endroit (tasks/notetaker/design.md, écran 1).
@MainActor
@Observable
final class RecordingTabModel {
    enum Phase: Equatable {
        /// Un appel vient de commencer : rien ne démarre sans un clic.
        case offer(CallPlatform)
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
    var onRecordOffer: () -> Void = {}
    var onDeclineOffer: () -> Void = {}
}
