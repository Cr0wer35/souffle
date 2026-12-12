import Foundation
import SouffleCore

/// Ce qu'a donné une demande de notes.
enum NotesOutcome: Equatable, Sendable {
    case written
    /// La réunion passe en « sans compte rendu », sa transcription est gardée ; la raison est montrée telle quelle.
    case failed(reason: String)
}

/// Écrit le compte rendu d'une réunion : un appel à Claude (Opus, effort moyen, sortie structurée) sur la
/// transcription, lu par `MeetingNotesParser`, enregistré par `saveNotes`. Les journaux ne portent que des durées et
/// des états, jamais le texte.
@MainActor
final class MeetingNotesWriter {
    private static let maxTokens = 16_000
    /// Une heure de réunion, environ 15 000 jetons à lire : le budget est large (T12).
    private static let timeout: TimeInterval = 120

    private let openStore: () throws -> any MeetingStore
    private let apiKey: () -> String
    private let languageCode: () -> String?

    init(openStore: @escaping () throws -> any MeetingStore, apiKey: @escaping () -> String,
         languageCode: @escaping () -> String?) {
        self.openStore = openStore
        self.apiKey = apiKey
        self.languageCode = languageCode
    }

    func write(for id: UUID) async -> NotesOutcome {
        let started = ProcessInfo.processInfo.systemUptime
        let outcome: NotesOutcome
        do {
            outcome = try await write(for: id, in: try openStore())
        } catch {
            outcome = .failed(reason: Self.reason(for: error))
        }
        if case .failed = outcome { await markFailed(id) }
        let elapsed = Int(((ProcessInfo.processInfo.systemUptime - started) * 1000).rounded())
        switch outcome {
        case .written: Log.meetings.notice("Notes written, notes=\(elapsed, privacy: .public)")
        case .failed: Log.meetings.error("Notes failed after \(elapsed, privacy: .public) ms")
        }
        return outcome
    }

    private func write(for id: UUID, in store: any MeetingStore) async throws -> NotesOutcome {
        guard let record = try await store.load(id) else { return .failed(reason: "Réunion introuvable") }
        let turns = SpeakerTurn.turns(from: record.segments)
        guard !turns.isEmpty else { return .failed(reason: "Rien n’a été transcrit") }
        let request = MeetingNotesPrompt.make(turns: turns, names: record.speakerNames, platform: record.platform,
                                              startedAt: record.startedAt, languageCode: languageCode())
        let client = AnthropicMessagesClient(apiKey: apiKey(), log: Log.meetings)
        guard let text = try await client.send(system: request.system, user: request.user, model: .careful, effort: .medium,
                                               maxTokens: Self.maxTokens, timeout: Self.timeout,
                                               outputSchemaJSON: request.schemaJSON) else {
            return .failed(reason: "Claude n’a pas écrit ces notes")
        }
        guard let notes = try? MeetingNotesParser.parse(text) else { return .failed(reason: "Réponse de Claude illisible") }
        try await store.saveNotes(notes.keepingDone(from: record.notes), for: id)
        // Le titre de l'enregistrement (« Appel Google Meet ») laisse la place à celui des notes ; un titre choisi
        // par l'utilisateur reste, même renommé pendant la rédaction : il est relu maintenant.
        if !notes.title.isEmpty, let current = try await store.load(id),
           current.title == MeetingRecord.defaultTitle(platform: current.platform) {
            try await store.rename(id, to: notes.title)
        }
        return .written
    }

    /// Une réunion sans compte rendu passe en « sans compte rendu » ; une régénération ratée garde les notes
    /// d'avant et leur état.
    private func markFailed(_ id: UUID) async {
        guard let store = try? openStore(), let record = try? await store.load(id), record.notes == nil else { return }
        try? await store.markNotesFailed(id)
    }

    private static func reason(for error: Error) -> String {
        switch error {
        case let error as FormattingError:
            switch error {
            case .missingAPIKey, .keyRejected, .noCredit, .overloaded: error.localizedDescription
            case .declined, .server, .invalidRequest: "Claude n’a pas pu répondre"
            }
        case let error as URLError where error.code == .timedOut: "Claude n’a pas répondu à temps"
        case is URLError: "Connexion impossible"
        default: "Réunions illisibles"
        }
    }
}
