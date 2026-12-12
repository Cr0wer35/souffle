import Observation
import SouffleCore

/// Ce que montre le bord droit de l'écran : la carte « Prendre des notes ? » au début d'un appel, la languette
/// d'enregistrement pendant la réunion, puis la carte « Compte rendu prêt », au même endroit (tasks/notetaker/design.md,
/// écran 1).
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
        /// Les notes de la réunion enregistrée sont écrites ; `detail` : « 42 min · 3 actions ».
        case notesReady(detail: String)

        /// Une carte, pas la languette : elle reste quand aucun enregistrement ne tourne.
        var isCard: Bool {
            switch self {
            case .offer, .notesReady: true
            case .recording, .reconnecting, .paused, .saved, .stopped: false
            }
        }
    }

    var phase: Phase = .recording
    /// Temps enregistré, pauses exclues.
    var recordedSeconds: Double = 0
    /// Le pointeur est sur la languette : « Pause » et « Arrêter » apparaissent.
    var isHovered = false

    var onPause: () -> Void = {}
    var onResume: () -> Void = {}
    var onStop: () -> Void = {}
    /// Le message pour prévenir les participants vient d'être copié.
    var consentCopied = false

    var onRecordOffer: () -> Void = {}
    var onDeclineOffer: () -> Void = {}
    var onCopyConsent: () -> Void = {}
    var onOpenNotes: () -> Void = {}
}
