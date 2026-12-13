import AVFoundation
import Foundation
import SouffleCore

/// Une capture en cours : micro, porte audio, transcription en streaming, contexte lu en arrière-plan.
/// Avec les clés de l'utilisateur, la connexion de transcription s'ouvre dès l'appui ; l'audio n'y part qu'à l'ouverture
/// de la porte. Par le serveur de Souffle, elle attend cette ouverture : chaque tap sur Globe ou fn+flèche demanderait
/// sinon un des jetons comptés du jour.
@MainActor
struct DictationSession {
    let id = UUID()
    /// Lu en arrière-plan pendant que l'utilisateur parle ; attendu seulement à la mise en forme.
    let context: Task<FocusedTextContext, Never>
    let transcription: Task<String, Error>
    var timeline = DictationTimeline()
    /// fn + ctrl : la parole est une consigne pour Claude (réécrire la sélection, ou écrire à la place).
    var isCommand = false
    private let audio: AudioCapture
    private let gate: AudioGate

    /// Raisons de ne pas démarrer, connues dès l'appui ; affichées seulement si l'appui est confirmé.
    enum Refusal: Error {
        case notSignedIn, microphoneDenied, secureInput, microphoneUnavailable

        var message: String {
            switch self {
            case .notSignedIn: SouffleServer.isAvailable ? SouffleAPIError.signedOut.pillMessage : "Ajoutez vos clés API"
            case .microphoneDenied: "Autorisez le micro"
            case .secureInput: "Champ protégé : dictée désactivée"
            case .microphoneUnavailable: "Micro indisponible"
            }
        }

        /// La configuration guidée sait réparer ce cas.
        var opensSetup: Bool { self == .notSignedIn || self == .microphoneDenied }
    }

    /// Démarre la capture, ou dit pourquoi c'est impossible.
    /// - `onLevel` : niveau du micro, appelé sur le thread audio.
    /// - `onMicrophoneLost` : le micro a disparu et n'a pas pu être relancé.
    /// - `onTokenNearlyUsedUp` : le quota ne laisse plus que quelques secondes à cette dictée.
    static func start(
        onLevel: @escaping @Sendable (Float) -> Void,
        onMicrophoneLost: @escaping @Sendable () -> Void,
        onTokenNearlyUsedUp: @escaping @Sendable () -> Void
    ) -> Result<DictationSession, Refusal> {
        let access = Credentials.access
        guard access.isReady else { return .failure(.notSignedIn) }
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else { return .failure(.microphoneDenied) }
        // Saisie sécurisée active (champ mot de passe) : on n'ouvre ni le micro ni la connexion.
        guard !PasteInserter.isSecureInputActive else { return .failure(.secureInput) }

        let (stream, continuation) = AsyncStream<Data>.makeStream()
        let gate = AudioGate(continuation: continuation)
        let audio = AudioCapture()
        do {
            try audio.start(
                onChunk: { chunk in
                    gate.send(chunk.pcm)
                    onLevel(chunk.level)
                },
                onFailure: onMicrophoneLost
            )
        } catch {
            Log.audio.error("Microphone start failed: \(error.localizedDescription, privacy: .public)")
            gate.finish()
            return .failure(.microphoneUnavailable)
        }

        let transcriber = ElevenLabsTranscriber(
            connector: ScribeConnector(access: access),
            languageCode: Preferences.languageCode.isEmpty ? nil : Preferences.languageCode,
            keyterms: PersonalDictionary.keyterms(from: Preferences.dictionary),
            removesFillers: !Preferences.formatsWithClaude,
            onTokenNearlyUsedUp: onTokenNearlyUsedUp
        )
        let connectsAtOnce = if case .ownKeys = access { true } else { false }
        return .success(DictationSession(
            context: Task { await FocusedTextReader.read() },
            transcription: Task {
                if !connectsAtOnce {
                    guard await gate.waitUntilOpen() else { throw CancellationError() }
                }
                return try await transcriber.transcribe(audio: stream)
            },
            audio: audio,
            gate: gate
        ))
    }

    private init(context: Task<FocusedTextContext, Never>, transcription: Task<String, Error>, audio: AudioCapture, gate: AudioGate) {
        self.context = context
        self.transcription = transcription
        self.audio = audio
        self.gate = gate
    }

    /// L'appui est une vraie dictée : l'audio retenu part, puis la suite en direct.
    func confirm() {
        gate.open()
    }

    /// Le micro reste ouvert un court instant après le relâchement : on relâche souvent la touche pendant la
    /// dernière syllabe, qui serait sinon coupée (« la 20- »).
    static let releaseTail: Duration = .milliseconds(200)

    /// Touche relâchée : l'heure compte pour les mesures de latence.
    mutating func markReleased() {
        timeline.markReleased()
    }

    /// Fin de la parole : plus de micro. L'audio retenu ne part pas encore (voir `sendRemainingAudio`).
    func stopMicrophone() {
        audio.stop()
    }

    /// Envoie l'audio retenu et clôt le flux. À n'appeler qu'une fois le champ vérifié non sécurisé.
    func sendRemainingAudio() {
        gate.open()
        gate.finish()
    }

    /// Abandon : plus de micro, rien de ce qui a été retenu n'est envoyé.
    func discard() {
        audio.stop()
        gate.finish()
        transcription.cancel()
        context.cancel()
    }
}
