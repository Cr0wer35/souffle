import AppKit
import AVFoundation
import SouffleCore

/// Orchestration d'une dictée : fn → micro + contexte + transcription en streaming → Claude → collage.
@MainActor
final class DictationController {
    private static let silenceCheckDelay: Duration = .milliseconds(1500)
    /// Sur l'échelle perçue de AudioLevel : en dessous, le micro n'a rien capté.
    private static let silenceThreshold: Float = 0.05
    /// Filet de sécurité si un relâchement de fn n'arrive jamais.
    private static let maximumSession: Duration = .seconds(600)
    /// fn utilisé avec une autre touche est annulé en quelques dizaines de ms : la pastille n'apparaît
    /// qu'après ce délai, pour ne pas clignoter à chaque fn+Suppr.
    private static let pillDelay: Duration = .milliseconds(120)

    private let openSettings: () -> Void
    private let history: HistoryStore
    private let pill = PillPanel()
    private lazy var hotkey = FnKeyMonitor { [weak self] actions in self?.handle(actions) }
    private var trustWatchdog: Task<Void, Never>?
    private var session: Session?

    /// Une dictée en cours. L'audio passe par un AsyncStream pour garder l'ordre des morceaux.
    private struct Session {
        let id = UUID()
        /// Lu en arrière-plan pendant que l'utilisateur parle ; attendu seulement à la mise en forme.
        let context: Task<FocusedTextContext, Never>
        let audio: AudioCapture
        let continuation: AsyncStream<Data>.Continuation
        let transcription: Task<String, Error>
        var timeline = DictationTimeline()
    }

    init(history: HistoryStore, openSettings: @escaping () -> Void) {
        self.history = history
        self.openSettings = openSettings
    }

    /// Démarre l'écoute de fn, et la coupe dès que l'Accessibilité n'est plus accordée.
    func start() {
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
            case .start: begin()
            case .lockHandsFree:
                // Pas de dictée en cours (clés absentes, micro indisponible) : rien à verrouiller.
                guard session != nil else {
                    hotkey.endSession()
                    return
                }
                pill.show(.listening(handsFree: true))
            case .finish: end()
            case .cancel: cancel()
            }
        }
    }

    // MARK: - Début

    private func begin() {
        guard session == nil else { return }
        guard Credentials.isComplete else {
            hotkey.endSession()
            pill.flash(.warning("Ajoutez vos clés API"), for: .seconds(2))
            openSettings()
            return
        }

        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            hotkey.endSession()
            pill.flash(.warning("Autorisez le micro"), for: .seconds(2))
            openSettings()
            return
        }

        // Saisie sécurisée active (champ mot de passe) : on n'ouvre ni le micro ni la connexion.
        guard !PasteInserter.isSecureInputActive else {
            hotkey.endSession()
            Log.dictation.notice("Secure input on: dictation refused")
            pill.flash(.warning("Champ protégé : dictée désactivée"), for: .seconds(2.5))
            return
        }

        let context = Task { await FocusedTextReader.read() }
        let (stream, continuation) = AsyncStream<Data>.makeStream()
        let transcriber = ElevenLabsTranscriber(
            apiKey: Credentials.get(.transcription) ?? "",
            languageCode: Preferences.languageCode.isEmpty ? nil : Preferences.languageCode
        )
        // La connexion s'ouvre dès l'appui, en parallèle du micro.
        let transcription = Task { try await transcriber.transcribe(audio: stream) }

        let audio = AudioCapture()
        let pillModel = pill.model
        do {
            try audio.start { chunk in
                continuation.yield(chunk.pcm)
                Task { @MainActor in pillModel.push(level: chunk.level) }
            }
        } catch {
            Log.audio.error("Microphone start failed: \(error.localizedDescription, privacy: .public)")
            continuation.finish()
            transcription.cancel()
            context.cancel()
            hotkey.endSession()
            pill.flash(.warning("Micro indisponible"), for: .seconds(2))
            return
        }

        let session = Session(context: context, audio: audio, continuation: continuation, transcription: transcription)
        self.session = session
        Log.dictation.info("Dictation started")
        pill.model.resetLevels()
        showPillIfStillListening(sessionID: session.id)
        stopIfFieldIsSecure(sessionID: session.id, context: context)
        watchForSilentMicrophone(sessionID: session.id)
        enforceMaximumDuration(sessionID: session.id)
    }

    private func showPillIfStillListening(sessionID: UUID) {
        Task { @MainActor in
            try? await Task.sleep(for: Self.pillDelay)
            guard session?.id == sessionID else { return }
            if case .listening = pill.model.phase { return } // déjà affichée (mains libres)
            pill.show(.listening(handsFree: false))
        }
    }

    /// Le contexte (lu en arrière-plan) révèle un champ mot de passe : on coupe tout de suite,
    /// avant que plus d'audio ne parte chez le fournisseur de transcription.
    private func stopIfFieldIsSecure(sessionID: UUID, context: Task<FocusedTextContext, Never>) {
        Task { @MainActor in
            guard await context.value.isSecure, session?.id == sessionID else { return }
            Log.dictation.notice("Secure field detected: dictation stopped")
            cancel()
            hotkey.endSession()
            pill.flash(.warning("Champ protégé : dictée désactivée"), for: .seconds(2.5))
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
            end()
            hotkey.endSession()
        }
    }

    // MARK: - Fin

    /// Arrête la capture et jette tout (appui trop court, permission retirée, arrêt de l'app).
    private func cancel() {
        guard let session = takeSession() else { return }
        session.transcription.cancel()
        session.context.cancel()
        Log.dictation.info("Dictation cancelled")
        pill.show(.hidden)
    }

    /// Arrête la capture et traite ce qui a été dit.
    private func end() {
        guard var session = takeSession() else { return }
        session.timeline.markReleased()
        pill.show(.processing)
        Task { @MainActor in
            await finish(session)
        }
    }

    private func takeSession() -> Session? {
        guard let session else { return nil }
        self.session = nil
        session.audio.stop()
        session.continuation.finish()
        return session
    }

    private func finish(_ session: Session) async {
        var timeline = session.timeline
        do {
            let transcript = try await session.transcription.value.trimmingCharacters(in: .whitespacesAndNewlines)
            timeline.markTranscribed()
            guard !transcript.isEmpty else {
                pill.flash(.warning("Rien entendu"), for: .seconds(1.5))
                return
            }
            // Champ mot de passe au départ, ou saisie sécurisée maintenant : rien ne part chez Claude, rien n'est collé.
            let context = await session.context.value
            guard !context.isSecure, !PasteInserter.isSecureInputActive else {
                Log.dictation.notice("Secure field: nothing formatted or pasted")
                pill.flash(.warning("Champ protégé : rien n’a été collé"), for: .seconds(2.5))
                return
            }
            let formatter = ClaudeFormatter(apiKey: Credentials.get(.anthropic) ?? "", model: Preferences.formattingModel)
            let formatted = try await formatter.format(transcript: transcript, context: context)
            timeline.markFormatted()
            let text = Typography.fit(formatted, after: context.textBefore)

            await PasteInserter.insert(text)
            timeline.markPasted()
            let words = text.split(whereSeparator: { $0.isWhitespace }).count
            history.append(DictationRecord(date: Date(), appName: context.appName, words: words, latencyMs: timeline.afterReleaseMs))
            Log.dictation.info("Dictation pasted (\(words, privacy: .public) words) — \(timeline.summary, privacy: .public)")
            pill.flash(.inserted(words: words), for: .seconds(1.2))
        } catch {
            // Détail complet (cas et cause) dans les logs ; message court dans la pastille.
            Log.dictation.error("Dictation failed: \(String(describing: error), privacy: .public)")
            pill.flash(.warning(error.localizedDescription), for: .seconds(3))
        }
    }
}
