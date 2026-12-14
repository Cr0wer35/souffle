import Foundation

/// Une question posée sur une réunion et sa réponse, gardées avec elle sur ce Mac.
public struct MeetingExchange: Equatable, Sendable, Identifiable {
    public let id: UUID
    public let askedAt: Date
    /// Telle qu'elle est montrée (`MeetingQuestion.title`).
    public let question: String
    /// Telle que Claude l'a écrite ; `MeetingAnswer` la met en forme.
    public var answer: String
    /// La réponse s'est arrêtée avant sa fin : connexion perdue, ou trop longue.
    public var isCut: Bool

    public init(id: UUID = UUID(), askedAt: Date = Date(), question: String, answer: String, isCut: Bool = false) {
        self.id = id
        self.askedAt = askedAt
        self.question = question
        self.answer = answer
        self.isCut = isCut
    }
}
