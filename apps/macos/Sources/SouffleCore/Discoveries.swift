/// « À découvrir », sur l'Accueil : ce que la personne a déjà essayé, d'après ce qui existe, et s'il reste de quoi le montrer.
public struct Discoveries: Equatable, Sendable {
    public enum Item: CaseIterable, Sendable {
        case rewrite, correct, meeting, words
    }

    /// Ce que ce Mac sait faire : pas de réunion sans le son des autres.
    public let items: [Item]
    public let done: Set<Item>
    private let dismissed: Bool

    public init(hasRewritten: Bool, correctionOn: Bool, hasMeeting: Bool, hasWords: Bool, dismissed: Bool,
                canRecordMeetings: Bool = true) {
        let facts: [(Item, Bool)] = [(.rewrite, hasRewritten), (.correct, correctionOn), (.meeting, hasMeeting), (.words, hasWords)]
        items = Item.allCases.filter { $0 != .meeting || canRecordMeetings }
        done = Set(facts.filter(\.1).map(\.0)).intersection(items)
        self.dismissed = dismissed
    }

    public var isComplete: Bool { done.count == items.count }
    public var isShown: Bool { !dismissed && !isComplete }
}
