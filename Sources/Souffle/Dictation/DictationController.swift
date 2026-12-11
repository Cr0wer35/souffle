import AppKit

/// Orchestration d'une dictée : fn → micro + contexte + transcription en streaming → Claude → collage.
@MainActor
final class DictationController {
    private static let minimumPress: Duration = .milliseconds(250)
    private static let silenceCheckDelay: Duration = .milliseconds(1500)
    private static let silenceThreshold: Float = 0.01

    private let openSettings: () -> Void
    private let pill = PillPanel()
    private lazy var hotkey = FnKeyMonitor { [weak self] event in self?.handle(event) }

    private var session: Session?

    /// Une dictée en cours. L'audio passe par un AsyncStream pour garder l'ordre des morceaux.
    private struct Session {
        let id = UUID()
        let startedAt = ContinuousClock.now
        let context: FocusedTextContext
        let audio: AudioCapture
        let continuation: AsyncStream<Data>.Continuation
        let transcription: Task<String, Error>
        var peakLevel: Float = 0
    }

    init(openSettings: @escaping () -> Void) {
        self.openSettings = openSettings
    }

    func start() {
        if !hotkey.start() {
            // Le tap ne se crée qu'une fois l'Accessibilité accordée : on réessaie en silence.
            Task { @MainActor in
                while !hotkey.start() {
                    try? await Task.sleep(for: .seconds(1))
                }
            }
        }
    }

    private func handle(_ event: FnKeyMonitor.Event) {
        switch event {
        case .pressed: begin()
        case .handsFreeLocked: pill.show(.listening(handsFree: true))
        case .released: end()
        }
    }

    // MARK: - Début

    private func begin() {
        guard session == nil else { return }
        guard Credentials.isComplete else {
            pill.flash(.warning("Ajoutez vos clés API"), for: .seconds(2))
            openSettings()
            return
        }

        let context = FocusedTextReader.read()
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
            continuation.finish()
            transcription.cancel()
            pill.flash(.warning("Micro indisponible"), for: .seconds(2))
            return
        }

        let session = Session(context: context, audio: audio, continuation: continuation, transcription: transcription)
        self.session = session
        pill.model.resetLevels()
        pill.show(.listening(handsFree: false))
        watchForSilentMicrophone(sessionID: session.id)
    }

    private func watchForSilentMicrophone(sessionID: UUID) {
        Task { @MainActor in
            try? await Task.sleep(for: Self.silenceCheckDelay)
            guard session?.id == sessionID else { return }
            if pill.model.levels.allSatisfy({ $0 < Self.silenceThreshold }) {
                pill.show(.warning("Micro silencieux"))
            }
        }
    }

    // MARK: - Fin

    private func end() {
        guard let session else { return }
        self.session = nil
        hotkey.endHandsFree()
        session.audio.stop()
        session.continuation.finish()

        if ContinuousClock.now - session.startedAt < Self.minimumPress {
            session.transcription.cancel()
            pill.show(.hidden)
            return
        }

        pill.show(.processing)
        Task { @MainActor in
            await finish(session)
        }
    }

    private func finish(_ session: Session) async {
        do {
            let transcript = try await session.transcription.value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !transcript.isEmpty else {
                pill.flash(.warning("Rien entendu"), for: .seconds(1.5))
                return
            }
            let formatter = ClaudeFormatter(apiKey: Credentials.get(.anthropic) ?? "", model: Preferences.formattingModel)
            let formatted = try await formatter.format(transcript: transcript, context: session.context)
            let text = Typography.fit(formatted, after: session.context.textBefore)

            await PasteInserter.insert(text)
            let words = text.split(whereSeparator: \.isWhitespace).count
            pill.flash(.inserted(words: words), for: .seconds(1.2))
        } catch {
            pill.flash(.warning(error.localizedDescription), for: .seconds(3))
        }
    }
}
