import Foundation

/// Lit la réponse JSON de Claude en `MeetingNotes`, sans faire confiance à sa forme.
public enum MeetingNotesParser {
    public enum ParseError: Error, Equatable {
        case notJSON
        /// Rien à lire : ni résumé, ni aucune liste, ou des mots vides (`MeetingNotes.isBlank`).
        case empty
    }

    /// Les questions proposées : deux au plus, assez courtes pour tenir dans un bouton.
    private static let suggestionCount = 2
    private static let longestSuggestion = 44

    /// Exige un objet JSON où il y a quelque chose à lire ; les parties absentes deviennent vides, les éléments vides
    /// sont écartés, les clés inconnues ignorées. `userNotes` : les notes envoyées avec la demande ; sans elles, aucune
    /// ligne ne peut en venir.
    public static func parse(_ text: String, userNotes: String = "", recipe: ReportRecipe = .standard) throws -> MeetingNotes {
        guard let object = object(text) else { throw ParseError.notJSON }
        let notes = read(object, userNotes: userNotes, recipe: recipe)
        guard !notes.parts.isEmpty, !notes.isBlank else { throw ParseError.empty }
        return notes
    }

    /// Ce qu'il y a déjà à lire d'une réponse qui s'écrit encore ; nil tant qu'il n'y a rien.
    public static func draft(_ text: String, userNotes: String = "", recipe: ReportRecipe = .standard) -> MeetingNotes? {
        guard let object = PartialJSON.closings(of: text).lazy.compactMap(object).first else { return nil }
        let notes = read(object, userNotes: userNotes, recipe: recipe)
        return notes.parts.isEmpty ? nil : notes
    }

    private static func object(_ text: String) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any]
    }

    private static func read(_ object: [String: Any], userNotes: String, recipe: ReportRecipe) -> MeetingNotes {
        let hasNotes = cleaned(userNotes) != nil
        let decisions = (object["decisions"] as? [Any] ?? []).compactMap { point($0, hasNotes: hasNotes) }
        let actions = (object["actions"] as? [Any] ?? []).compactMap { action($0, hasNotes: hasNotes) }
        let openQuestions = (object["open_questions"] as? [Any] ?? []).compactMap { point($0, hasNotes: hasNotes) }
        return MeetingNotes(title: cleaned(object["title"]) ?? "", summary: cleaned(object["summary"]) ?? "",
                                 decisions: decisions, actions: actions, openQuestions: openQuestions,
                                 suggestions: suggestions(object["suggestions"]), recipe: recipe,
                                 sections: sections(object["sections"], hasNotes: hasNotes),
                                 order: (object["order"] as? [Any] ?? []).compactMap(cleaned))
    }

    /// Une partie sans titre ou sans ligne n'en est pas une.
    private static func sections(_ value: Any?, hasNotes: Bool) -> [NoteSection] {
        (value as? [Any] ?? []).compactMap { value in
            guard let item = value as? [String: Any], let title = cleaned(item["title"]) else { return nil }
            let points = (item["points"] as? [Any] ?? []).compactMap { point($0, hasNotes: hasNotes) }
            return points.isEmpty ? nil : NoteSection(title: title, points: points)
        }
    }

    private static func suggestions(_ value: Any?) -> [String] {
        Array((value as? [Any] ?? []).compactMap(cleaned).filter { $0.count <= longestSuggestion }.prefix(suggestionCount))
    }

    /// `{text, at}`, ou une simple chaîne (sans heure).
    private static func point(_ value: Any, hasNotes: Bool) -> NotePoint? {
        if let text = cleaned(value) { return NotePoint(text: text) }
        guard let item = value as? [String: Any], let text = cleaned(item["text"]) else { return nil }
        return NotePoint(text: text, atMs: time(item["at"]), fromNote: hasNotes ? piece(item["from_note"], of: text) : nil)
    }

    private static func action(_ value: Any, hasNotes: Bool) -> ActionItem? {
        guard let item = value as? [String: Any], let text = cleaned(item["text"]) else { return nil }
        return ActionItem(text: text, owner: cleaned(item["owner"]), due: cleaned(item["due"]), atMs: time(item["at"]),
                          fromNote: hasNotes ? piece(item["from_note"], of: text) : nil)
    }

    /// Le morceau de la ligne qui vient d'une note ; nil s'il n'y est pas tel quel.
    private static func piece(_ value: Any?, of text: String) -> String? {
        cleaned(value).flatMap { text.contains($0) ? $0 : nil }
    }

    /// L'heure recopiée de la transcription (« 12:04 ») ; nil si elle manque ou ne se lit pas.
    private static func time(_ value: Any?) -> Int? {
        cleaned(value).flatMap(MeetingClock.milliseconds(fromLabel:))
    }

    /// Le texte sans espaces autour, à la typographie française, ou nil s'il est absent, vide ou n'est pas du texte.
    private static func cleaned(_ value: Any?) -> String? {
        guard let text = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            return nil
        }
        return Typography.french(text)
    }
}
