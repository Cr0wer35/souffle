import Foundation

/// Notes d'une réunion, écrites par Claude à la fin. Forme JSON stable : elle est stockée telle quelle
/// (`notes_json`) avec son numéro de format (`notes_version`), pour d'autres lecteurs que cette app.
///
/// Format 4 : `suggestions`, des questions à proposer sur cette réunion ; `recipe`, `sections` et `order`, un compte rendu à la façon de l'utilisateur. Format 3 : `from_note`, le morceau d'une ligne repris d'une note de l'utilisateur. Format 2 : décisions et points restés ouverts sont des objets `{text, at_ms}`, chaque action porte `at_ms` et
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
    /// Comment il a été écrit.
    public var recipe: ReportRecipe
    /// Parties demandées par l'utilisateur, en plus des quatre habituelles.
    public var sections: [NoteSection]
    /// L'ordre demandé : des `PartKey`, ou le titre d'une des `sections`. Vide : l'ordre habituel.
    public var order: [String]

    public init(title: String, summary: String, decisions: [NotePoint] = [], actions: [ActionItem] = [],
                openQuestions: [NotePoint] = [], suggestions: [String] = [], recipe: ReportRecipe = .standard,
                sections: [NoteSection] = [], order: [String] = []) {
        self.title = title
        self.summary = summary
        self.decisions = decisions
        self.actions = actions
        self.openQuestions = openQuestions
        self.suggestions = suggestions
        self.recipe = recipe
        self.sections = sections
        self.order = order
    }

    private enum CodingKeys: String, CodingKey {
        case title, summary, decisions, actions, suggestions, recipe, sections, order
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
        recipe = (try? container.decodeIfPresent(ReportRecipe.self, forKey: .recipe)) ?? .standard
        sections = try container.decodeIfPresent([NoteSection].self, forKey: .sections) ?? []
        order = try container.decodeIfPresent([String].self, forKey: .order) ?? []
    }

    /// Les parties habituelles, telles que `order` les nomme.
    public enum PartKey: String, CaseIterable, Sendable {
        case summary, decisions, actions
        case openQuestions = "open_questions"
    }

    public enum Part: Equatable, Sendable {
        case summary(String)
        case decisions([NotePoint])
        case actions([ActionItem])
        case openQuestions([NotePoint])
        case section(NoteSection)
    }

    /// Ce qu'il y a à lire, dans l'ordre demandé. Une partie écrite que `order` a oubliée vient à la fin : rien ne se perd.
    /// Sans rien de décidé ni à faire (un podcast, un cours), les questions ouvertes passent après les sujets.
    public var parts: [Part] {
        let subjects = sections.filter { !$0.points.isEmpty }.map { (key: $0.title, part: Part.section($0)) }
        // Deux parties peuvent porter le même nom : chaque nom de `order` en prend une, la première qui reste.
        var left = decisions.isEmpty && actions.isEmpty
            ? usual([.summary]) + subjects + usual([.openQuestions])
            : usual(PartKey.allCases) + subjects
        var ordered: [Part] = []
        for key in order {
            if let index = left.firstIndex(where: { $0.key == key }) { ordered.append(left.remove(at: index).part) }
        }
        return ordered + left.map(\.part)
    }

    private func usual(_ keys: [PartKey]) -> [(key: String, part: Part)] {
        keys.compactMap { key in part(key).map { (key.rawValue, $0) } }
    }

    private func part(_ key: PartKey) -> Part? {
        switch key {
        case .summary: summary.isEmpty ? nil : .summary(summary)
        case .decisions: decisions.isEmpty ? nil : .decisions(decisions)
        case .actions: actions.isEmpty ? nil : .actions(actions)
        case .openQuestions: openQuestions.isEmpty ? nil : .openQuestions(openQuestions)
        }
    }

    /// Rien n'est dit : aucune ligne n'a deux mots. Claude répond parfois au bon format avec « x » pour tout texte.
    public var isBlank: Bool {
        let lines = [summary] + (decisions + openQuestions + sections.flatMap(\.points)).map(\.text) + actions.map(\.text)
        return !lines.contains { $0.split(whereSeparator: \.isWhitespace).count > 1 }
    }

    /// Coche ou décoche une action, à sa place ou retrouvée par son texte si le compte rendu a changé. Faux : elle n'y est plus.
    public mutating func setDone(_ done: Bool, action text: String, at index: Int) -> Bool {
        let isInPlace = actions.indices.contains(index) && actions[index].text == text
        guard let found = isInPlace ? index : actions.firstIndex(where: { $0.text == text }) else { return false }
        actions[found].done = done
        return true
    }

    /// Les mêmes notes, avec les cases de `previous` pour les actions dont le texte n'a pas changé : réécrire le compte
    /// rendu, ou en montrer un autre, ne défait pas ce qui a été coché ou décoché.
    public func keepingDone(from previous: MeetingNotes?) -> MeetingNotes {
        let done = Dictionary((previous?.actions ?? []).map { (MeetingSearch.normalized($0.text), $0.done) }, uniquingKeysWith: { $0 || $1 })
        var notes = self
        for index in notes.actions.indices {
            notes.actions[index].done = done[MeetingSearch.normalized(notes.actions[index].text)] ?? notes.actions[index].done
        }
        return notes
    }
}

/// Une partie que l'utilisateur a demandée (« Risques »), et ses lignes.
public struct NoteSection: Codable, Equatable, Sendable {
    public var title: String
    public var points: [NotePoint]

    public init(title: String, points: [NotePoint]) {
        self.title = title
        self.points = points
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
