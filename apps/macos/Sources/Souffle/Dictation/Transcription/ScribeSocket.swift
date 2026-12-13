import Foundation
import SouffleCore
import os

/// Ouvre les sockets de transcription, pour la dictée comme pour les réunions : avec la clé de l'utilisateur, ou avec un
/// jeton à usage unique demandé au serveur de Souffle (un par socket), dont les secondes sont déclarées à la fermeture.
struct ScribeConnector: Sendable {
    let access: ServiceAccess
    var tokens = SouffleServer.transcriptionTokens

    /// Ce qui serait déclaré après un arrêt brutal est noté à ce rythme.
    private static let progressInterval: Duration = .seconds(30)

    /// Ouvre un socket, attend que la session commence, le donne à `body`, puis le ferme quoi qu'il arrive.
    func withSocket<Value: Sendable>(_ request: ElevenLabsRequest,
                                     _ body: (ScribeSocket) async throws -> Value) async throws -> Value {
        switch access {
        case .missing:
            throw TranscriptionError.souffle(.signedOut)
        case .ownKeys(let apiKey, _):
            let socket = ScribeSocket(request.urlRequest(apiKey: apiKey), purpose: request.purpose, access: access, token: nil)
            defer { socket.close() }
            try await socket.waitForSessionStart()
            return try await body(socket)
        case .souffle(let session):
            let token = try await mint(for: request.purpose, session: session)
            let socket = ScribeSocket(request.urlRequest(token: token.token), purpose: request.purpose, access: access, token: token)
            let progress = Task { [tokens] in
                while !Task.isCancelled {
                    try await Task.sleep(for: Self.progressInterval)
                    await tokens.progressed(token.tokenId, seconds: socket.sentSeconds)
                }
            }
            let result: Result<Value, any Error>
            do {
                try await socket.waitForSessionStart()
                result = .success(try await body(socket))
            } catch {
                result = .failure(error)
            }
            progress.cancel()
            socket.close()
            await tokens.closed(token.tokenId, seconds: socket.sentSeconds, session: session)
            return try result.get()
        }
    }

    private func mint(for purpose: ElevenLabsRequest.Purpose, session: String) async throws(TranscriptionError) -> TranscriptionToken {
        let log = ScribeSocket.log(for: purpose)
        let started = ContinuousClock.now
        do {
            let token = try await tokens.token(for: purpose, session: session)
            log.info("Transcription token, mint_ms=\(started.elapsedMilliseconds, privacy: .public)")
            return token
        } catch {
            log.error("Transcription token refused: \(error.rawValue, privacy: .public), mint_ms=\(started.elapsedMilliseconds, privacy: .public)")
            throw .souffle(error)
        }
    }
}

/// Un socket ouvert chez ElevenLabs. Compte l'audio envoyé : c'est lui que le quota mesure.
final class ScribeSocket: Sendable {
    /// Nil avec les clés de l'utilisateur : rien ne limite la durée du socket.
    let token: TranscriptionToken?
    private let task: URLSessionWebSocketTask
    private let purpose: ElevenLabsRequest.Purpose
    private let access: ServiceAccess
    private let openedAt = ContinuousClock.now
    private let sentBytes = OSAllocatedUnfairLock(initialState: 0)

    init(_ request: URLRequest, purpose: ElevenLabsRequest.Purpose, access: ServiceAccess, token: TranscriptionToken?) {
        self.token = token
        self.purpose = purpose
        self.access = access
        task = URLSession.shared.webSocketTask(with: request)
        task.resume()
    }

    var sentSeconds: Double {
        Double(sentBytes.withLock { $0 }) / Double(ReplayBuffer.bytesPerMillisecond * 1_000)
    }

    /// La coupure vient de la limite de son jeton : un nouveau socket prend la suite, rien n'est en panne.
    var usedUpItsToken: Bool {
        token?.wasUsedUp(after: openedAt.duration(to: .now)) ?? false
    }

    func send(_ pcm: Data, commit: Bool = false) async throws {
        try await task.send(.string(ElevenLabsRequest.audioMessage(pcm, commit: commit)))
        sentBytes.withLock { $0 += pcm.count }
    }

    /// Le prochain message. ElevenLabs signale ses refus par un message avant de fermer la connexion : ils sont levés.
    /// `URLSessionWebSocketTask.receive()` ignore l'annulation : sans fermer la connexion, elle attendrait qu'ElevenLabs la
    /// ferme, et le jeton ne serait pas déclaré d'ici là.
    func receive() async throws -> ScribeEvent {
        let message = try await withTaskCancellationHandler { try await task.receive() } onCancel: { close() }
        let event = switch message {
        case .string(let string): ScribeEventDecoder.decode(Data(string.utf8))
        case .data(let bytes): ScribeEventDecoder.decode(bytes)
        @unknown default: throw TranscriptionError.unexpectedClose
        }
        if case .failure(let failure) = event { throw reported(failure) }
        return event
    }

    fileprivate func waitForSessionStart() async throws {
        do {
            while try await receive() != .sessionStarted {}
        } catch let error as TranscriptionError {
            throw error
        } catch {
            // Poignée de main refusée : le code HTTP dit pourquoi (clé, quota…), le message système non.
            let status = (task.response as? HTTPURLResponse)?.statusCode
            Self.log(for: purpose).error("Transcription connection failed, HTTP \(status ?? 0, privacy: .public): \(error.localizedDescription, privacy: .public)")
            throw TranscriptionError.connection(status: status, access: access)
        }
    }

    fileprivate func close() {
        task.cancel(with: .normalClosure, reason: nil)
    }

    /// Le message court affiché à l'utilisateur ; le type d'une erreur du serveur va dans les journaux. Son texte y est
    /// masqué : rien ne garantit qu'il ne cite pas un mot du dictionnaire ou de la dictée.
    private func reported(_ failure: ScribeFailure) -> TranscriptionError {
        if case .server(let type, let message) = failure {
            Self.log(for: purpose).error("Transcription server message \(type, privacy: .public): \(message, privacy: .private)")
        }
        return TranscriptionError(failure, access: access)
    }

    fileprivate static func log(for purpose: ElevenLabsRequest.Purpose) -> Logger {
        purpose == .dictation ? Log.dictation : Log.meetings
    }
}

extension ContinuousClock.Instant {
    /// Pour les mesures des journaux.
    var elapsedMilliseconds: Int {
        Int(duration(to: .now) / .milliseconds(1))
    }
}
