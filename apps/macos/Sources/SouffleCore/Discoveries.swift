/// « À découvrir », sur l'Accueil : ce que la personne a déjà essayé, d'après ce qui existe, et s'il reste de quoi le montrer.
public struct Discoveries: Equatable, Sendable {
    public enum Item: CaseIterable, Sendable {
        case rewrite, correct, meeting, words
    }

    public let done: Set<Item>
    private let dismissed: Bool

    public init(hasRewritten: Bool, correctionOn: Bool, hasMeeting: Bool, hasWords: Bool, dismissed: Bool) {
        let facts: [(Item, Bool)] = [(.rewrite, hasRewritten), (.correct, correctionOn), (.meeting, hasMeeting), (.words, hasWords)]
        done = Set(facts.filter(\.1).map(\.0))
        self.dismissed = dismissed
    }

    public var isComplete: Bool { done.count == Item.allCases.count }
    public var isShown: Bool { !dismissed && !isComplete }
}
