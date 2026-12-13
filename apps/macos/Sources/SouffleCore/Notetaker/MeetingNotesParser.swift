import Foundation

/// Lit la réponse JSON de Claude en `MeetingNotes`, sans faire confiance à sa forme.
public enum MeetingNotesParser {
    public enum ParseError: Error, Equatable {
        case notJSON
        case missingSummary
    }

    /// Exige un objet JSON avec un résumé non vide ; les listes absentes deviennent vides, les éléments vides
    /// sont écartés, les clés inconnues ignorées.
    public static func parse(_ text: String) throws -> MeetingNotes {
        guard let object = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any] else {
            throw ParseError.notJSON
        }
        guard let summary = cleaned(object["summary"]) else { throw ParseError.missingSummary }
        let decisions = (object["decisions"] as? [Any] ?? []).compactMap(point)
        let actions = (object["actions"] as? [Any] ?? []).compactMap(action)
        let openQuestions = (object["open_questions"] as? [Any] ?? []).compactMap(point)
        return MeetingNotes(title: cleaned(object["title"]) ?? "", summary: summary, decisions: decisions, actions: actions,
                            openQuestions: openQuestions)
    }

    /// `{text, at}`, ou une simple chaîne (sans heure).
    private static func point(_ value: Any) -> NotePoint? {
        if let text = cleaned(value) { return NotePoint(text: text) }
        guard let item = value as? [String: Any], let text = cleaned(item["text"]) else { return nil }
        return NotePoint(text: text, atMs: time(item["at"]))
    }

    private static func action(_ value: Any) -> ActionItem? {
        guard let item = value as? [String: Any], let text = cleaned(item["text"]) else { return nil }
        return ActionItem(text: text, owner: cleaned(item["owner"]), due: cleaned(item["due"]), atMs: time(item["at"]))
    }

    /// L'heure recopiée de la transcription (« 12:04 ») ; nil si elle manque ou ne se lit pas.
    private static func time(_ value: Any?) -> Int? {
        cleaned(value).flatMap(MeetingClock.milliseconds(fromLabel:))
    }

    /// Le texte sans espaces autour, ou nil s'il est absent, vide ou n'est pas du texte.
    private static func cleaned(_ value: Any?) -> String? {
        guard let text = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            return nil
        }
        return text
    }
}
