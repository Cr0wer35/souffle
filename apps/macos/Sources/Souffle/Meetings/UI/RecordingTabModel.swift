import Observation
import SouffleCore

/// Ce que montre le bord de l'écran : la carte « Prendre des notes ? » au début d'un appel, la languette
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
        /// Plus un mot depuis longtemps : « Votre réunion est terminée ? ». L'enregistrement continue.
        case endQuestion(stopsAlone: Bool)
        /// Plus rien n'est capté ; la réunion s'écrit.
        case saving
        /// Fin normale, montrée quelques secondes, une fois la réunion écrite.
        case saved
        /// L'écriture finale a échoué.
        case notSaved
        /// Fin sur un échec ; la réunion est gardée comme interrompue.
        case stopped(reason: String)
        /// Les notes de la réunion enregistrée sont écrites ; `detail` : « 42 min · 3 actions ».
        case notesReady(detail: String)

        var moment: RecordingTabForm.Moment {
            switch self {
            case .recording, .offer, .notesReady: .recording
            case .reconnecting: .reconnecting
            case .paused: .paused
            case .endQuestion: .asking
            case .saving, .saved: .ending
            case .notSaved, .stopped: .trouble
            }
        }

        /// Une carte, pas la languette : elle reste quand aucun enregistrement ne tourne.
        var isCard: Bool {
            switch self {
            case .offer, .notesReady: true
            case .recording, .reconnecting, .paused, .endQuestion, .saving, .saved, .notSaved, .stopped: false
            }
        }
    }

    var phase: Phase = .recording
    /// Temps enregistré, pauses exclues.
    var recordedSeconds: Double = 0
    /// Le pointeur est sur la languette : elle s'ouvre, avec ses boutons.
    var isHovered = false
    /// Les premières secondes de l'enregistrement, ou d'une coupure : elle est ouverte sans qu'on la survole.
    var isAnnouncing = false
    /// La petite fenêtre de l'appel est ouverte : elle remplace la languette.
    var isWindowOpen = false
    var size = Preferences.recordingTabSize
    var edge = EdgePlacement.stored.edge

    var form: RecordingTabForm {
        .make(phase.moment, size: size, isHovered: isHovered, isAnnouncing: isAnnouncing, isWindowOpen: isWindowOpen)
    }

    /// Clic sur la languette, ou « Mes notes ».
    var onOpenWindow: () -> Void = {}
    var onPause: () -> Void = {}
    var onResume: () -> Void = {}
    var onStop: () -> Void = {}
    var onKeepRecording: () -> Void = {}
    /// Le message pour prévenir les participants vient d'être copié.
    var consentCopied = false

    var onRecordOffer: () -> Void = {}
    var onDeclineOffer: () -> Void = {}
    var onCopyConsent: () -> Void = {}
    var onOpenNotes: () -> Void = {}
}
