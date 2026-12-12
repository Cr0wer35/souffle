import Foundation
import SouffleCore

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

    /// Demande les notes, puis écrit ce que décide `NotesUpdate` : les notes, ou la raison de l'échec.
    func write(for id: UUID) async {
        let started = ProcessInfo.processInfo.systemUptime
        do {
            let store = try openStore()
            guard let record = try await store.load(id) else { return }
            let result = await notes(for: record)
            // Relue : un titre choisi ou une case cochée pendant la rédaction ne doivent pas être défaits.
            guard let current = try await store.load(id) else { return }
            switch NotesUpdate.after(result, for: current) {
            case .notes(let notes, let title):
                try await store.saveNotes(notes, for: id)
                if let title { try await store.rename(id, to: title) }
            case .failure(let reason, let status):
                try await store.saveNotesFailure(reason, status: status, for: id)
            }
            let elapsed = Int(((ProcessInfo.processInfo.systemUptime - started) * 1000).rounded())
            switch result {
            case .written: Log.meetings.notice("Notes written, notes=\(elapsed, privacy: .public)")
            case .failed: Log.meetings.error("Notes failed after \(elapsed, privacy: .public) ms")
            }
        } catch {
            Log.meetings.error("Notes not saved: \(String(describing: type(of: error)), privacy: .public)")
        }
    }

    private func notes(for record: MeetingRecord) async -> NotesResult {
        let turns = SpeakerTurn.turns(from: record.segments)
        guard !turns.isEmpty else { return .failed(reason: "Rien n’a été transcrit") }
        let request = MeetingNotesPrompt.make(turns: turns, names: record.speakerNames, platform: record.platform,
                                              startedAt: record.startedAt, languageCode: languageCode())
        let client = AnthropicMessagesClient(apiKey: apiKey(), log: Log.meetings)
        do {
            guard let text = try await client.send(system: request.system, user: request.user, model: .careful,
                                                   effort: .medium, maxTokens: Self.maxTokens, timeout: Self.timeout,
                                                   outputSchemaJSON: request.schemaJSON) else {
                return .failed(reason: "Claude n’a pas écrit ces notes")
            }
            guard let notes = try? MeetingNotesParser.parse(text) else { return .failed(reason: "Réponse de Claude illisible") }
            return .written(notes)
        } catch {
            return .failed(reason: Self.reason(for: error))
        }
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
        default: "Claude n’a pas pu répondre"
        }
    }
}
