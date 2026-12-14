import AppKit
import Observation
import SouffleCore

/// Les questions posées sur une réunion et leurs réponses, les mêmes dans la petite fenêtre et sur sa page. La réponse
/// s'écrit au fil de l'eau ; finie, elle est gardée avec la réunion (`MeetingConversations`).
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

    /// Ce qu'il faut pour proposer des questions, sans relire toute la réunion.
    struct Outline {
        let isLive: Bool
        /// Les questions écrites avec le compte rendu.
        let written: [String]
    }

    enum Ending: Equatable {
        case whole
        /// Trop longue : la fin manque.
        case cut
        case refused
        case failed(String)
    }

    /// Ce qui répond, morceau par morceau : Claude (`MeetingAnswerer`), ou une réponse d'exemple pour les images.
    typealias Answer = @MainActor (MeetingQuestion.Request, _ write: @escaping @MainActor (String) -> Void) async -> Ending

    private(set) var exchanges: [MeetingExchange] = []
    /// La question dont la réponse s'écrit.
    private(set) var writing: UUID?
    var draft = ""
    private(set) var failure: String?
    /// Réponse qu'on vient de copier : sa coche se montre un instant.
    private(set) var justCopied: UUID?
    /// Le fil suit la réponse qui s'écrit, sauf si l'on est remonté lire.
    var followsEnd = true

    @ObservationIgnored private let meeting: () -> Meeting
    @ObservationIgnored private let outline: () -> Outline
    @ObservationIgnored private let answer: Answer
    @ObservationIgnored private let keep: @MainActor (MeetingExchange) async -> Bool
    @ObservationIgnored private var asked: MeetingQuestion?
    @ObservationIgnored private var asking: Task<Void, Never>?

    /// `keep` : enregistre une réponse finie ; faux si le disque l'a refusée.
    init(meeting: @escaping () -> Meeting, outline: @escaping () -> Outline, answer: @escaping Answer,
         keep: @escaping @MainActor (MeetingExchange) async -> Bool) {
        self.meeting = meeting
        self.outline = outline
        self.answer = answer
        self.keep = keep
    }

    var isAsking: Bool { writing != nil }
    var isLive: Bool { outline().isLive }
    var shortcuts: [MeetingQuestion] {
        let outline = outline()
        return MeetingQuestion.shortcuts(isLive: outline.isLive, written: outline.written, asked: exchanges.map(\.question))
    }

    /// Les questions d'avant, relues du disque ; une question a pu être posée entre-temps.
    func restore(_ kept: [MeetingExchange]) {
        let here = Set(exchanges.map(\.id))
        exchanges = kept.filter { !here.contains($0.id) } + exchanges
    }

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
        let request = question.request(turns: meeting.turns, names: meeting.names, userNotes: meeting.userNotes,
                                       earlier: exchanges, isLive: meeting.isLive)
        let exchange = MeetingExchange(question: question.title, answer: "")
        exchanges.append(exchange)
        (asked, writing, followsEnd) = (question, exchange.id, true)
        if case .typed = question { draft = "" }
        asking = Task {
            let ending = await answer(request) { [weak self] in self?.write($0, in: exchange.id) }
            // Arrêtée : `stop` l'a déjà finie.
            if !Task.isCancelled { finish(ending) }
        }
    }

    /// Ce qui est déjà écrit reste ; si rien ne l'est, la question s'en va.
    func stop() {
        asking?.cancel()
        finish(nil)
    }

    /// La réunion est effacée : la réponse en route ne s'enregistre nulle part.
    func abandon() {
        asking?.cancel()
        writing = nil
    }

    private func write(_ text: String, in id: UUID) {
        guard writing == id, let index = exchanges.lastIndex(where: { $0.id == id }) else { return }
        exchanges[index].answer += text
    }

    /// `ending` nil : arrêtée par l'utilisateur.
    private func finish(_ ending: Ending?) {
        guard let id = writing, let index = exchanges.lastIndex(where: { $0.id == id }) else { return }
        writing = nil
        guard ending != .refused, !MeetingAnswer(exchanges[index].answer).isEmpty else {
            exchanges.remove(at: index)
            // Tapée, elle revient dans le champ, sauf si la suivante y est déjà ; un raccourci est encore là.
            if case .typed(let text) = asked, draft.isEmpty { draft = text }
            switch ending {
            case nil: break
            case .failed(let reason): failure = reason + "."
            default: failure = "Souffle n’a pas pu répondre à cette question."
            }
            return
        }
        exchanges[index].isCut = ending != .whole
        if case .failed(let reason) = ending { failure = reason + "." }
        let finished = exchanges[index]
        Task {
            if await !keep(finished) { failure = "Cette réponse n’a pas pu être enregistrée sur ce Mac. Copiez-la si vous en avez besoin." }
        }
    }

    func copy(_ exchange: MeetingExchange) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(MeetingAnswer(exchange.answer).text, forType: .string)
        justCopied = exchange.id
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            if justCopied == exchange.id { justCopied = nil }
        }
    }
}
