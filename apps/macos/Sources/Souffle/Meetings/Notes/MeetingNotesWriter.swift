import Foundation
import SouffleCore

/// Écrit le compte rendu d'une réunion : un appel à Claude (Opus, effort bas, aussi juste que moyen : `docs/research/meeting-models.md`, sortie structurée) sur la
/// transcription, lu par `MeetingNotesParser`, enregistré par `saveNotes`. Les journaux ne portent que des durées et
/// des états, jamais le texte.
@MainActor
final class MeetingNotesWriter {
    private static let maxTokens = 16_000
    /// Une heure de réunion, environ 15 000 jetons à lire : le budget est large (T12).
    private static let timeout: Duration = .seconds(120)

    private let openStore: () throws -> any MeetingStore
    /// Les notes de l'utilisateur telles qu'il les voit : le disque a pu refuser les dernières.
    private let userNotes: (MeetingRecord) -> String
    private let access: () -> ServiceAccess
    private let languageCode: () -> String?

    init(openStore: @escaping () throws -> any MeetingStore, userNotes: @escaping (MeetingRecord) -> String,
         access: @escaping () -> ServiceAccess,
         languageCode: @escaping () -> String?) {
        self.openStore = openStore
        self.userNotes = userNotes
        self.access = access
        self.languageCode = languageCode
    }

    /// Demande les notes, puis écrit ce que décide `NotesUpdate` : les notes, ou la raison de l'échec.
    func write(for id: UUID, recipe: ReportRecipe) async {
        let started = ProcessInfo.processInfo.systemUptime
        do {
            let store = try openStore()
            guard var record = try await store.load(id) else { return }
            record.userNotes = userNotes(record)
            let result = await notes(for: record, recipe: recipe)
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

    private func notes(for record: MeetingRecord, recipe: ReportRecipe) async -> NotesResult {
        let turns = record.turns
        guard !turns.isEmpty else { return .failed(reason: "Rien n’a été transcrit") }
        let request = MeetingNotesPrompt.make(turns: turns, names: record.speakerNames, userNotes: record.userNotes,
                                              platform: record.platform,
                                              startedAt: record.startedAt, languageCode: languageCode(), recipe: recipe)
        let client = AnthropicClient(access: access())
        do {
            // Avec un schéma, un refus ou une réponse coupée par la limite de jetons rendent nil.
            guard let text = try await client.send(system: request.system, userMessage: request.user, model: .careful,
                                                   maxTokens: Self.maxTokens, timeout: Self.timeout, effort: .low,
                                                   outputSchemaJSON: request.schemaJSON, log: Log.meetings) else {
                return .failed(reason: "Claude n’a pas écrit ces notes")
            }
            guard let notes = try? MeetingNotesParser.parse(text, userNotes: record.userNotes, recipe: recipe) else {
                return .failed(reason: "Réponse de Claude illisible")
            }
            return .written(notes)
        } catch {
            return .failed(reason: error.meetingReason)
        }
    }
}
