import Foundation

/// Une partie de la réunion en texte, pour « Copier » : celle qu'on lit. Le compte rendu et la transcription portent le
/// titre et la date.
public enum MeetingMarkdown {
    public enum Part: Sendable {
        case report
        case transcript
    }

    public static func render(_ record: MeetingRecord, part: Part, timeZone: TimeZone = .current) -> String {
        var lines = ["# \(record.title)", "", date(record.startedAt, timeZone: timeZone)]
        if part == .report, let notes = record.notes {
            lines += report(notes)
        }
        if part == .transcript, !record.segments.isEmpty {
            // Espace insécable avant les deux-points : typographie française.
            lines += ["", "## Transcription", ""] + record.turns.map {
                "[\(MeetingClock.label($0.startMs))] \($0.label(names: record.speakerNames))\u{00A0}: \($0.text)"
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// Un compte rendu court est une seule liste, sans titres, comme à l'écran.
    private static func report(_ notes: MeetingNotes) -> [String] {
        let flat = notes.recipe.style == .short
        var lines = flat ? [""] : []
        for part in notes.parts {
            let (title, content) = switch part {
            case .summary(let text): ("Résumé", [text])
            case .decisions(let points): ("Décisions", points.map { "- \($0.text)" })
            case .actions(let actions): ("Actions", actions.map(actionLine))
            case .openQuestions(let points): ("Points restés ouverts", points.map { "- \($0.text)" })
            case .section(let section): (section.title, section.points.map { "- \($0.text)" })
            }
            lines += (flat ? [] : ["", "## \(title)", ""]) + content
        }
        return lines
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
