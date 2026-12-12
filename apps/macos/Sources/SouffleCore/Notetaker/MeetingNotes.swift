/// Notes d'une réunion, écrites par Claude à la fin. Forme JSON stable : elle est stockée telle quelle
/// (`notes_json`) avec son numéro de format (`notes_version`).
public struct MeetingNotes: Codable, Equatable, Sendable {
    /// Version du format JSON ci-dessous ; à incrémenter si un champ change de sens.
    public static let formatVersion = 1

    public var title: String
    public var summary: String
    public var decisions: [String]
    public var actions: [ActionItem]

    public init(title: String, summary: String, decisions: [String] = [], actions: [ActionItem] = []) {
        self.title = title
        self.summary = summary
        self.decisions = decisions
        self.actions = actions
    }
}

/// Une action à mener, avec son responsable et son échéance quand la réunion les a dits.
public struct ActionItem: Codable, Equatable, Sendable {
    public var text: String
    public var owner: String?
    public var due: String?

    public init(text: String, owner: String? = nil, due: String? = nil) {
        self.text = text
        self.owner = owner
        self.due = due
    }
}
