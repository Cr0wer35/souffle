import Foundation
import SouffleCore

/// Une conversation par réunion, gardée le temps que Souffle tourne : fermer la petite fenêtre ou changer de page
/// n'arrête pas une réponse. Sur le disque, les questions vivent et s'effacent avec leur réunion.
@MainActor
final class MeetingConversations {
    private let openStore: () throws -> any MeetingStore
    private let answer: MeetingConversation.Answer
    private var conversations: [UUID: MeetingConversation] = [:]

    init(openStore: @escaping () throws -> any MeetingStore, answer: @escaping MeetingConversation.Answer) {
        self.openStore = openStore
        self.answer = answer
    }

    func conversation(of id: UUID, meeting: @escaping () -> MeetingConversation.Meeting,
                      outline: @escaping () -> MeetingConversation.Outline) -> MeetingConversation {
        if let conversation = conversations[id] { return conversation }
        let conversation = MeetingConversation(meeting: meeting, outline: outline, answer: answer) { [openStore] exchange in
            do {
                try await openStore().saveQuestion(exchange, of: id)
            } catch MeetingStoreError.notFound {
                // La réunion vient d'être effacée : ses questions aussi.
            } catch {
                Log.meetings.error("Question not saved: \(error.localizedDescription, privacy: .public)")
                return false
            }
            return true
        }
        conversations[id] = conversation
        Task {
            do {
                conversation.restore(try await openStore().questions(of: id))
            } catch {
                Log.meetings.error("Questions unreadable: \(error.localizedDescription, privacy: .public)")
            }
        }
        return conversation
    }

    /// Les autres réunions n'existent plus.
    func keep(only ids: Set<UUID>) {
        for (id, conversation) in conversations where !ids.contains(id) {
            conversation.abandon()
            conversations[id] = nil
        }
    }
}
