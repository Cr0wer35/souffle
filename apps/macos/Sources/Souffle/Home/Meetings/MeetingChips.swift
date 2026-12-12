import SouffleCore
import SwiftUI

/// Étiquette d'une réunion : fond clair, texte appuyé, comme l'app d'une dictée dans l'Historique.
struct MeetingChip: View {
    let text: String
    var style: Style = .neutral
    var icon: String?

    enum Style {
        case neutral, lime, red, amber

        var fill: Color {
            switch self {
            case .neutral: Theme.surface
            case .lime: Theme.lime100
            case .red: MeetingColors.redSoft
            case .amber: MeetingColors.amberSoft
            }
        }

        var ink: Color {
            switch self {
            case .neutral: Theme.secondaryText
            case .lime: Theme.lime950
            case .red: MeetingColors.red
            case .amber: MeetingColors.amberText
            }
        }
    }

    var body: some View {
        HStack(spacing: 5) {
            if let icon { Image(systemName: icon).font(.system(size: 9, weight: .bold)) }
            Text(text).lineLimit(1)
        }
        .font(AppFont.font(11, .semibold)).foregroundStyle(style.ink)
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background(Capsule().fill(style.fill))
        .fixedSize()
    }
}

/// Couleurs propres aux réunions, hors de la marque : l'enregistrement (rouge), l'interruption et la pause (ambre),
/// et une couleur par voix dans la transcription.
enum MeetingColors {
    static let red = Color(hex: 0xD92D20)
    static let redSoft = Color(hex: 0xFDE7E5)
    static let amber = Color(hex: 0xFFB454)
    static let amberSoft = Color(hex: 0xFFF1DC)
    static let amberText = Color(hex: 0x8A4B00)

    /// « Moi » en vert de la marque ; les autres voix tournent sur cette palette.
    private static let voices: [Color] = [
        Color(hex: 0x2F6FDE), Color(hex: 0xB4471F), Color(hex: 0x7B3FBF), Color(hex: 0x0E8A7A), Color(hex: 0xC2185B),
    ]

    static func voice(source: TranscriptSource, speakerIndex: Int?) -> Color {
        guard source == .system else { return Theme.lime700 }
        guard let speakerIndex else { return Theme.secondaryText }
        return voices[speakerIndex % voices.count]
    }
}

/// Ce qu'on dit d'une réunion dans la liste et dans l'en-tête du compte rendu.
enum MeetingLabels {
    /// `writingNotes` : une demande de notes est en cours pour cette réunion.
    static func status(_ status: MeetingStatus, writingNotes: Bool) -> (text: String, style: MeetingChip.Style) {
        if writingNotes { return ("Rédaction…", .neutral) }
        return switch status {
        case .recording: ("En cours", .red)
        case .transcribed: ("Transcrite", .neutral)
        case .notesReady: ("Compte rendu prêt", .lime)
        case .notesFailed: ("Sans compte rendu", .neutral)
        case .interrupted: ("Interrompue", .amber)
        }
    }

    /// « 42 min », « 1 h 05 », « moins d’une minute » ; une réunion en cours compte jusqu'à maintenant.
    static func duration(of record: MeetingRecord, now: Date = Date()) -> String {
        let minutes = Int(((record.endedAt ?? now).timeIntervalSince(record.startedAt) / 60).rounded())
        if minutes < 1 { return "moins d’une minute" }
        if minutes < 60 { return "\(minutes) min" }
        return String(format: "%d h %02d", minutes / 60, minutes % 60)
    }

    /// « Moi » compte pour une voix ; chaque voix reconnue dans le son du Mac pour une autre.
    static func voices(of record: MeetingRecord) -> String {
        var voices = Set<String>()
        for segment in record.segments {
            voices.insert(segment.source == .microphone ? "moi" : "voix-\(segment.speakerIndex.map(String.init) ?? "?")")
        }
        return voices.count <= 1 ? "1 voix" : "\(voices.count) voix"
    }

    static func actions(of record: MeetingRecord) -> String? {
        guard let count = record.notes?.actions.count, count > 0 else { return nil }
        return count == 1 ? "1 action" : "\(count) actions"
    }

    static func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    /// « ven. 12 déc. · 10:02 ».
    static func dateAndTime(_ date: Date) -> String {
        let day = date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(Locale(identifier: "fr_FR")))
        return "\(day) · \(time(date))"
    }
}
