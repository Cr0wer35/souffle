import Foundation

/// Une partie de la réunion en texte, pour « Copier » : celle qu'on lit. Le compte rendu et la transcription portent le
/// titre et la date ; les notes de l'utilisateur sont copiées telles quelles.
public enum MeetingMarkdown {
    public enum Part: Sendable {
        case report
        case userNotes
        case transcript
    }

    public static func render(_ record: MeetingRecord, part: Part, timeZone: TimeZone = .current) -> String {
        if part == .userNotes { return record.userNotes }
        var lines = ["# \(record.title)", "", date(record.startedAt, timeZone: timeZone)]
        if part == .report, let notes = record.notes {
            lines += ["", "## Résumé", "", notes.summary]
            if !notes.decisions.isEmpty {
                lines += ["", "## Décisions", ""] + notes.decisions.map { "- \($0.text)" }
            }
            if !notes.actions.isEmpty {
                lines += ["", "## Actions", ""] + notes.actions.map(actionLine)
            }
            if !notes.openQuestions.isEmpty {
                lines += ["", "## Points restés ouverts", ""] + notes.openQuestions.map { "- \($0.text)" }
            }
        }
        let turns = record.turns
        if part == .transcript, !turns.isEmpty {
            // Espace insécable avant les deux-points : typographie française.
            lines += ["", "## Transcription", ""] + turns.map {
                "[\(MeetingClock.label($0.startMs))] \($0.label(names: record.speakerNames))\u{00A0}: \($0.text)"
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private static func actionLine(_ action: ActionItem) -> String {
        let details = [action.owner, action.due.map { "échéance\u{00A0}: \($0)" }].compactMap { $0 }
        return details.isEmpty ? "- \(action.text)" : "- \(action.text) (\(details.joined(separator: ", ")))"
    }

    /// « 11 décembre 2026 à 14:30 ».
    private static func date(_ date: Date, timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.timeZone = timeZone
        formatter.dateFormat = "d MMMM yyyy 'à' HH:mm"
        return formatter.string(from: date)
    }
}
