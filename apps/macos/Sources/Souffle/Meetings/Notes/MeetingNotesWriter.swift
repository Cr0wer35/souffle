import Foundation
import SouffleCore

/// Écrit le compte rendu d'une réunion : un appel à Claude (Opus, effort bas, aussi juste que moyen : `docs/research/meeting-models.md`, sortie structurée) sur la
/// transcription, montré à mesure, lu par `MeetingNotesParser`, enregistré par `saveNotes`. Les journaux ne portent que des durées et
/// des états, jamais le texte.
@MainActor
final class MeetingNotesWriter {
    private static let maxTokens = 16_000
    /// Une heure de réunion, environ 15 000 jetons à lire : le budget est large (T12).
    private static let timeout: Duration = .seconds(120)
    /// Une réponse illisible ou qui ne dit rien est rare et ne revient pas : on redemande une fois.
    private static let attempts = 2
    private static let draftInterval: Duration = .milliseconds(80)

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

    /// Demande les notes, puis écrit ce que décide `NotesUpdate` : les notes, ou la raison de l'échec. `show` : ce qui est
    /// déjà écrit, au fil de la réponse ; nil quand elle recommence.
    func write(for id: UUID, recipe: ReportRecipe, show: @escaping @MainActor (MeetingNotes?) -> Void) async {
        let started = ProcessInfo.processInfo.systemUptime
        do {
            let store = try openStore()
            guard var record = try await store.load(id) else { return }
            record.userNotes = userNotes(record)
            let result = await notes(for: record, recipe: recipe, show: show)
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

    private func notes(for record: MeetingRecord, recipe: ReportRecipe, show: @escaping @MainActor (MeetingNotes?) -> Void) async -> NotesResult {
        let turns = record.turns
        guard !turns.isEmpty else { return .failed(reason: "Rien n’a été transcrit") }
        let prompt = MeetingNotesPrompt.make(turns: turns, names: record.speakerNames, userNotes: record.userNotes,
                                             platform: record.platform,
                                             startedAt: record.startedAt, languageCode: languageCode(), recipe: recipe)
        let request = AnthropicClient.Request(system: prompt.system, userMessage: prompt.user, model: .careful, maxTokens: Self.maxTokens,
                                              timeout: Self.timeout, outputSchemaJSON: prompt.schemaJSON, log: Log.meetings)
        let client = AnthropicClient(access: access())
        do {
            for attempt in 1...Self.attempts {
                show(nil)
                let reply = Reply(userNotes: record.userNotes, recipe: recipe, show: show)
                let end = try await client.stream(request) { reply.append($0) }
                guard end == .complete else { return .failed(reason: "Souffle n’a pas pu écrire ce compte rendu") }
                if let notes = try? MeetingNotesParser.parse(reply.text, userNotes: record.userNotes, recipe: recipe) { return .written(notes) }
                Log.meetings.error("Notes unreadable or blank, attempt \(attempt, privacy: .public), \(reply.text.count, privacy: .public) characters")
            }
            return .failed(reason: "La réponse reçue était vide")
        } catch {
            return .failed(reason: error.meetingReason)
        }
    }

    /// La réponse reçue jusqu'ici, relue au plus une fois par `draftInterval`.
    @MainActor
    private final class Reply {
        private(set) var text = ""
        private var shownAt: ContinuousClock.Instant?
        private let userNotes: String
        private let recipe: ReportRecipe
        private let show: @MainActor (MeetingNotes?) -> Void

        init(userNotes: String, recipe: ReportRecipe, show: @escaping @MainActor (MeetingNotes?) -> Void) {
            (self.userNotes, self.recipe, self.show) = (userNotes, recipe, show)
        }

        func append(_ piece: String) {
            text += piece
            let now = ContinuousClock.now
            if let shownAt, now - shownAt < MeetingNotesWriter.draftInterval { return }
            guard let draft = MeetingNotesParser.draft(text, userNotes: userNotes, recipe: recipe), !draft.isBlank else { return }
            shownAt = now
            show(draft)
        }
    }
}
