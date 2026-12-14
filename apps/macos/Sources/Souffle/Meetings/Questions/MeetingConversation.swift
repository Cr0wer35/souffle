import AppKit
import Observation
import SouffleCore

/// Les questions posées sur une réunion et leurs réponses, dans la petite fenêtre ou sur sa page. Rien n'est gardé :
/// elles partent avec la fenêtre ou la page.
@MainActor
@Observable
final class MeetingConversation {
    /// La réunion telle qu'elle est au moment de la question.
    struct Meeting {
        let turns: [SpeakerTurn]
        let names: [Int: String]
        let userNotes: String
        let isLive: Bool
    }

    /// Ce qui répond : Claude (`MeetingAnswerer`), ou une réponse d'exemple pour les images.
    typealias Answer = @MainActor ((system: String, user: String)) async -> Result<MeetingAnswer, MeetingAnswerer.Failure>

    struct Exchange: Identifiable {
        let id = UUID()
        let question: String
        /// Nil : Claude lit encore.
        var answer: MeetingAnswer?
    }

    private(set) var exchanges: [Exchange] = []
    var draft = ""
    /// Les réponses sont montrées à la place du contenu ; un clic sur un onglet y ramène.
    var isShown = false
    private(set) var failure: String?
    /// Réponse qu'on vient de copier : sa coche se montre un instant.
    private(set) var justCopied: UUID?
    let shortcuts: [MeetingQuestion]

    @ObservationIgnored private let meeting: () -> Meeting
    @ObservationIgnored private let answer: Answer
    @ObservationIgnored private var asking: Task<Void, Never>?

    init(shortcuts: [MeetingQuestion], meeting: @escaping () -> Meeting,
         answer: @escaping Answer) {
        self.shortcuts = shortcuts
        self.meeting = meeting
        self.answer = answer
    }

    var isAsking: Bool { exchanges.last.map { $0.answer == nil } ?? false }

    func askDraft() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty { ask(.typed(text)) }
    }

    func ask(_ question: MeetingQuestion) {
        guard !isAsking else { return }
        failure = nil
        let meeting = meeting()
        guard !meeting.turns.isEmpty else {
            failure = meeting.isLive ? "Rien n’a encore été dit." : "Rien n’a été transcrit."
            return
        }
        let earlier = exchanges.compactMap { exchange in
            exchange.answer.map { MeetingExchange(question: exchange.question, answer: $0.text) }
        }
        let request = question.request(turns: meeting.turns, names: meeting.names, userNotes: meeting.userNotes,
                                       earlier: earlier, isLive: meeting.isLive)
        exchanges.append(Exchange(question: question.title))
        if case .typed = question { draft = "" }
        isShown = true
        asking = Task {
            let result = await answer(request)
            guard !Task.isCancelled else { return }
            switch result {
            case .success(let answer):
                exchanges[exchanges.count - 1].answer = answer
            case .failure(let refusal):
                exchanges.removeLast()
                isShown = isShown && !exchanges.isEmpty
                failure = refusal.reason + "."
                // Tapée, elle revient dans le champ, sauf si la suivante y est déjà ; un raccourci est encore là.
                if case .typed(let text) = question, draft.isEmpty { draft = text }
            }
        }
    }

    /// La fenêtre ou la page se ferme : une réponse en route ne sert plus.
    func close() {
        asking?.cancel()
    }

    func copy(_ exchange: Exchange) {
        guard let answer = exchange.answer else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(answer.text, forType: .string)
        justCopied = exchange.id
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            if justCopied == exchange.id { justCopied = nil }
        }
    }
}
