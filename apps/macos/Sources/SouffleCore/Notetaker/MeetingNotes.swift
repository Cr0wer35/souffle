import Foundation

/// Notes d'une réunion, écrites par Claude à la fin. Forme JSON stable : elle est stockée telle quelle
/// (`notes_json`) avec son numéro de format (`notes_version`), pour d'autres lecteurs que cette app.
///
/// Format 4 : `suggestions`, des questions à proposer sur cette réunion. Format 3 : `from_note`, le morceau d'une ligne repris d'une note de l'utilisateur. Format 2 : décisions et points restés ouverts sont des objets `{text, at_ms}`, chaque action porte `at_ms` et
/// `done`. Le format 1 (décisions en simples chaînes, ni heure, ni points ouverts, ni case cochée) se lit toujours.
public struct MeetingNotes: Codable, Equatable, Sendable {
    /// Version du format JSON ci-dessous ; à incrémenter si un champ change de sens.
    public static let formatVersion = 4

    public var title: String
    public var summary: String
    public var decisions: [NotePoint]
    public var actions: [ActionItem]
    /// Questions posées sans réponse, points à reprendre.
    public var openQuestions: [NotePoint]
    /// Questions courtes, propres à cette réunion, proposées à côté du compte rendu : pas dans son texte.
    public var suggestions: [String]

    public init(title: String, summary: String, decisions: [NotePoint] = [], actions: [ActionItem] = [],
                openQuestions: [NotePoint] = [], suggestions: [String] = []) {
        self.title = title
        self.summary = summary
        self.decisions = decisions
        self.actions = actions
        self.openQuestions = openQuestions
        self.suggestions = suggestions
    }

    private enum CodingKeys: String, CodingKey {
        case title, summary, decisions, actions, suggestions
        case openQuestions = "open_questions"
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        title = try container.decode(String.self, forKey: .title)
        summary = try container.decode(String.self, forKey: .summary)
        decisions = try container.decode([NotePoint].self, forKey: .decisions)
        actions = try container.decode([ActionItem].self, forKey: .actions)
        openQuestions = try container.decodeIfPresent([NotePoint].self, forKey: .openQuestions) ?? []
        suggestions = try container.decodeIfPresent([String].self, forKey: .suggestions) ?? []
    }

    /// Les mêmes notes, avec les cases déjà cochées dans `previous` pour les actions dont le texte n'a pas changé :
    /// « Régénérer » ne défait pas ce qui a été fait.
    public func keepingDone(from previous: MeetingNotes?) -> MeetingNotes {
        let done = Set((previous?.actions ?? []).filter(\.done).map { MeetingSearch.normalized($0.text) })
        var notes = self
        for index in notes.actions.indices where done.contains(MeetingSearch.normalized(notes.actions[index].text)) {
            notes.actions[index].done = true
        }
        return notes
    }
}

/// Une ligne des notes (décision, point resté ouvert) et le moment de la réunion où elle a été dite.
public struct NotePoint: Codable, Equatable, Sendable, ExpressibleByStringLiteral {
    public var text: String
    /// Position dans la réunion (ms depuis le début) ; nil quand Claude ne l'a pas située.
    public var atMs: Int?
    /// Le morceau de `text` qui vient d'une note de l'utilisateur ; nil : la ligne ne vient que de la transcription.
    public var fromNote: String?

    public init(text: String, atMs: Int? = nil, fromNote: String? = nil) {
        self.text = text
        self.atMs = atMs
        self.fromNote = fromNote
    }

    public init(stringLiteral text: String) {
        self.init(text: text)
    }

    private enum CodingKeys: String, CodingKey {
        case text
        case atMs = "at_ms"
        case fromNote = "from_note"
    }

    /// Format 1 : une décision était une simple chaîne.
    public init(from decoder: any Decoder) throws {
        if let text = try? decoder.singleValueContainer().decode(String.self) {
            self.init(text: text)
            return
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(text: try container.decode(String.self, forKey: .text),
                  atMs: try container.decodeIfPresent(Int.self, forKey: .atMs),
                  fromNote: try container.decodeIfPresent(String.self, forKey: .fromNote))
    }
}

/// Une action à mener, avec son responsable et son échéance quand la réunion les a dits, et sa case cochée.
public struct ActionItem: Codable, Equatable, Sendable {
    public var text: String
    public var owner: String?
    public var due: String?
    public var atMs: Int?
    /// Comme pour une décision (`NotePoint.fromNote`).
    public var fromNote: String?
    public var done: Bool

    public init(text: String, owner: String? = nil, due: String? = nil, atMs: Int? = nil, fromNote: String? = nil,
                done: Bool = false) {
        self.text = text
        self.owner = owner
        self.due = due
        self.atMs = atMs
        self.fromNote = fromNote
        self.done = done
    }

    private enum CodingKeys: String, CodingKey {
        case text, owner, due, done
        case atMs = "at_ms"
        case fromNote = "from_note"
    }

    /// Format 1 : ni heure, ni case cochée.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(text: try container.decode(String.self, forKey: .text),
                  owner: try container.decodeIfPresent(String.self, forKey: .owner),
                  due: try container.decodeIfPresent(String.self, forKey: .due),
                  atMs: try container.decodeIfPresent(Int.self, forKey: .atMs),
                  fromNote: try container.decodeIfPresent(String.self, forKey: .fromNote),
                  done: try container.decodeIfPresent(Bool.self, forKey: .done) ?? false)
    }
}
