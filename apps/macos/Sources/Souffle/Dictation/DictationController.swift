import AppKit
import SouffleCore

/// Réagit aux actions de la touche de dictée et montre l'état dans la pastille.
/// La capture vit dans `DictationSession`, le traitement dans `DictationPipeline`.
///
/// Avant `confirm` (maintien au-delà d'un tap, ou mains libres) : ni pastille, ni alerte, ni audio envoyé.
/// Le micro démarre quand même à l'appui, pour la rapidité : sur un tap Globe ou fn+flèche, l'indicateur micro de macOS
/// clignote brièvement.
@MainActor
final class DictationController {
    private static let silenceCheckDelay: Duration = .milliseconds(1500)
    /// Sur l'échelle perçue de AudioLevel : en dessous, le micro n'a rien capté.
    private static let silenceThreshold: Float = 0.05
    /// Filet de sécurité si un relâchement de la touche n'arrive jamais.
    private static let maximumSession: Duration = .seconds(600)
    /// Le temps que l'app visée lise le presse-papiers après ⌘V.
    private static let pasteSettles: Duration = .seconds(1)

    private let openSettings: () -> Void
    private var pipeline: DictationPipeline
    private let progress: ProgressStore
    private let pill = PillPanel()
    private let outputMuter = OutputMuter()
    private lazy var hotkey = DictationKeyMonitor { [weak self] actions in self?.handle(actions) }
    private var trustWatchdog: Task<Void, Never>?

    /// Capture préparée à l'appui, ou raison du refus, en attente de confirmation.
    private var session: DictationSession?
    private var refusal: DictationSession.Refusal?
    /// Dictées terminées encore en traitement (transcription, mise en forme, collage).
    private var sessionsInProcessing = 0
    private var isActive = false

    /// Vrai de l'appui sur fn jusqu'au collage (ou à l'abandon), faux ensuite. Appelé seulement quand cela change.
    var onActiveChanged: ((Bool) -> Void)?
    var onPasted: (String) -> Void {
        get { pipeline.onPasted }
        set { pipeline.onPasted = newValue }
    }
    var onRewritten: () -> Void {
        get { pipeline.onRewritten }
        set { pipeline.onRewritten = newValue }
    }
    /// Le serveur de Souffle a refusé la dictée, après que la pastille l'a dit.
    var onRefused: ((SouffleAPIError) -> Void)?
    /// Le micro écoute une dictée, de l'appui jusqu'à la fin de la parole : plus court que `onActiveChanged`.
    var onListeningChanged: ((Bool) -> Void)?
    /// Pendant l'enregistrement d'une réunion, le son reste : on entend les autres en dictant une note.
    var isMeetingRecording: () -> Bool = { false }

    init(history: HistoryStore, progress: ProgressStore, openSettings: @escaping () -> Void) {
        pipeline = DictationPipeline(history: history)
        self.progress = progress
        self.openSettings = openSettings
    }

    /// Démarre l'écoute de la touche de dictée, et la coupe dès que l'Accessibilité n'est plus accordée.
    func start() {
        outputMuter.start()
        hotkey.start()
        trustWatchdog = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                self?.syncHotkeyWithTrust()
            }
        }
    }

    /// À l'arrêt de l'app : plus aucun moniteur, plus aucune capture.
    func stop() {
        trustWatchdog?.cancel()
        hotkey.stop()
        cancel()
        outputMuter.restoreBeforeQuitting()
    }

    private func syncHotkeyWithTrust() {
        let trusted = Permissions.isAccessibilityTrusted
        if trusted, !hotkey.isRunning {
            hotkey.start()
        } else if !trusted, hotkey.isRunning {
            Log.permissions.notice("Accessibility no longer trusted: removing hotkey monitors")
            hotkey.stop()
        }
    }

    private func handle(_ actions: [FnStateMachine.Action]) {
        for action in actions {
            switch action {
            case .start: prepare()
            case .confirm: confirm()
            case .lockHandsFree: if let session { pill.show(.listening(handsFree: true, command: session.isCommand)) }
            case .finish: finish()
            case .cancel: cancel()
            }
        }
    }

    // MARK: - Appui

    /// Dès l'appui : on prépare tout, sans rien montrer ni envoyer.
    private func prepare() {
        guard session == nil, refusal == nil else { return }
        let pillModel = pill.model
        let result = DictationSession.start(
            onLevel: { level in Task { @MainActor in pillModel.push(level: level) } },
            onMicrophoneLost: { [weak self] in Task { @MainActor in self?.microphoneLost() } },
            onTokenNearlyUsedUp: { [weak self] in Task { @MainActor in self?.tokenNearlyUsedUp() } }
        )
        switch result {
        case .success(var started):
            started.isCommand = Self.controlIsDown
            session = started
            pill.model.resetLevels()
            Log.dictation.info("Dictation prepared")
            onListeningChanged?(true)
            publishActivity()
        case .failure(let reason):
            refusal = reason
        }
    }

    /// L'appui est une dictée : l'audio part, la pastille apparaît ; ou le refus est enfin expliqué.
    private func confirm() {
        if let refusal {
            explain(refusal)
            return
        }
        // ctrl tenu avec la touche de dictée, à l'appui ou au moment où le maintien est confirmé : mode commande.
        if Self.controlIsDown { self.session?.isCommand = true }
        guard let session else { return }
        if Preferences.mutesWhileDictating, !isMeetingRecording() { outputMuter.mute() }
        pill.show(.listening(handsFree: false, command: session.isCommand))
        Log.dictation.info("Dictation started\(session.isCommand ? " (command)" : "", privacy: .public)")
        watchForSilentMicrophone(sessionID: session.id)
        enforceMaximumDuration(sessionID: session.id)
        stopIfTranscriptionFails(session)
        openGateUnlessFieldIsSecure(session)
    }

    private static var controlIsDown: Bool {
        DictationKey.isControlDown(modifierRawValue: NSEvent.modifierFlags.rawValue)
    }

    private func explain(_ reason: DictationSession.Refusal) {
        refusal = nil
        hotkey.endSession()
        Log.dictation.notice("Dictation refused: \(String(describing: reason), privacy: .public)")
        pill.flash(.warning(reason.message), for: .seconds(2.5))
        if reason.opensSetup { openSettings() }
    }

    // MARK: - Pendant la dictée

    /// L'audio ne part qu'une fois le contexte lu (300 ms au plus, l'audio est retenu entre-temps) :
    /// pour un champ mot de passe, la dictée est annulée sans qu'aucun audio n'ait quitté le Mac.
    private func openGateUnlessFieldIsSecure(_ session: DictationSession) {
        Task { @MainActor in
            let isSecure = await SecureFieldGuard.isSecure(session.context.value)
            guard self.session?.id == session.id else { return }
            if isSecure {
                cancel()
                explain(.secureInput)
            } else {
                session.confirm()
            }
        }
    }

    private func watchForSilentMicrophone(sessionID: UUID) {
        Task { @MainActor in
            try? await Task.sleep(for: Self.silenceCheckDelay)
            guard session?.id == sessionID else { return }
            if pill.model.peakLevel < Self.silenceThreshold {
                Log.audio.notice("Microphone silent after 1.5 s")
                pill.show(.warning("Micro silencieux"))
            }
        }
    }

    private func enforceMaximumDuration(sessionID: UUID) {
        Task { @MainActor in
            try? await Task.sleep(for: Self.maximumSession)
            guard session?.id == sessionID else { return }
            Log.dictation.notice("Dictation stopped at the maximum duration")
            finish()
            hotkey.endSession()
        }
    }

    /// La transcription est déjà perdue (semaine gratuite utilisée, limite du jour, serveur injoignable) : le dire tout de
    /// suite, au lieu de laisser parler pour rien jusqu'au relâchement.
    private func stopIfTranscriptionFails(_ session: DictationSession) {
        Task { @MainActor in
            // Touche déjà relâchée : c'est le traitement qui affiche l'échec.
            guard case .failure(let error) = await session.transcription.result, self.session?.id == session.id else { return }
            Log.dictation.error("Transcription failed while listening: \(String(describing: error), privacy: .public)")
            cancel()
            hotkey.endSession()
            show(.failed(error))
        }
    }

    /// Le quota du jour s'épuise pendant la dictée : on traite ce qui a été dit tant que la connexion est ouverte. La
    /// dictée suivante dira que la limite est atteinte.
    private func tokenNearlyUsedUp() {
        guard session != nil else { return }
        Log.dictation.notice("Dictation stopped before its token runs out")
        finish()
        hotkey.endSession()
    }

    /// Le micro a changé et n'a pas pu être relancé : on traite ce qui a été dit, et on le signale.
    private func microphoneLost() {
        guard session != nil else { return }
        Log.audio.error("Microphone lost during dictation")
        finish()
        hotkey.endSession()
        pill.flash(.warning("Micro déconnecté"), for: .seconds(2.5))
    }

    // MARK: - Fin

    /// Abandon (tap isolé, fn+Suppr, permission retirée) : rien de ce qui a été retenu ne part.
    private func cancel() {
        refusal = nil
        guard let session else { return }
        self.session = nil
        session.discard()
        stoppedListening()
        Log.dictation.info("Dictation cancelled")
        pill.show(.hidden)
        publishActivity()
    }

    /// Fin de la parole : on traite ce qui a été dit.
    private func finish() {
        if let refusal {
            explain(refusal)
            return
        }
        guard var session else { return }
        // ctrl ajouté pendant le maintien, après la confirmation : c'est quand même une commande.
        if Self.controlIsDown { session.isCommand = true }
        self.session = nil
        session.markReleased()
        pill.show(.processing)
        sessionsInProcessing += 1
        Task { @MainActor [session] in
            defer {
                sessionsInProcessing -= 1
                publishActivity()
            }
            try? await Task.sleep(for: DictationSession.releaseTail)
            session.stopMicrophone()
            // Une autre dictée a pu commencer entre-temps : c'est elle qui rendra le son.
            if self.session == nil { stoppedListening() }
            // Un appui court peut se terminer avant que le contexte soit lu : l'audio ne part qu'après.
            guard await !SecureFieldGuard.isSecure(session.context.value) else {
                session.discard()
                show(.secureField)
                return
            }
            session.sendRemainingAudio()
            show(await pipeline.process(session))
        }
    }

    private func stoppedListening() {
        outputMuter.restore()
        onListeningChanged?(false)
    }

    private func publishActivity() {
        let active = session != nil || sessionsInProcessing > 0
        guard active != isActive else { return }
        isActive = active
        onActiveChanged?(active)
    }

    private func show(_ outcome: DictationPipeline.Outcome) {
        switch outcome {
        case .pasted(let words, nil, let counted):
            pill.flash(.inserted(words: words), for: .seconds(1.2))
            count(counted)
        case .pasted(_, let refusal?, let counted):
            pill.flash(.warning(refusal.pastedAsIsMessage), for: .seconds(2.5))
            count(counted)
            // Une fenêtre de Souffle ouverte tout de suite recevrait le ⌘V à la place de l'app visée.
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: Self.pasteSettles)
                self?.onRefused?(refusal)
            }
        case .nothingHeard: pill.flash(.warning("Rien entendu"), for: .seconds(1.5))
        case .secureField: pill.flash(.warning("Champ protégé\u{00A0}: rien n’a été collé"), for: .seconds(2.5))
        case .failed(let error):
            pill.flash(.warning(error.localizedDescription), for: .seconds(3))
            if let refusal = SouffleAPIError(in: error) { onRefused?(refusal) }
        }
    }

    /// Le jeu, son fichier et ses célébrations viennent après la coche : rien de neuf entre le collage et elle. Au tour
    /// suivant du fil principal, la coche déjà demandée ; dans l'ordre des dictées.
    private func count(_ counted: DictationPipeline.Counted) {
        Task { @MainActor [progress] in
            progress.record(words: counted.words, appName: counted.appName, style: counted.style)
        }
    }
}
