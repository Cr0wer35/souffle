import SouffleCore
import SwiftUI

/// La pastille d'une voix : l'initiale de son nom, ou son numéro tant qu'elle n'en a pas.
struct VoiceBadge: View {
    static let side: CGFloat = 28

    let turn: SpeakerTurn
    var names: [Int: String] = [:]

    var body: some View {
        let color = MeetingColors.voice(source: turn.source, speakerIndex: turn.speakerIndex)
        Text(turn.badge(names: names)).font(AppFont.font(13, .bold)).foregroundStyle(color)
            .frame(width: Self.side, height: Self.side)
            .background(Circle().fill(color.opacity(0.13)))
            .accessibilityHidden(true)
    }
}

/// Ce qu'une voix dit, en paragraphes ; `saying` : les mots en train d'arriver, en gris, à la suite.
struct TurnText: View {
    let turn: SpeakerTurn
    var saying: String?
    var color = Theme.ink

    var body: some View {
        let paragraphs = turn.paragraphs
        VStack(alignment: .leading, spacing: 9) {
            ForEach(Array(paragraphs.enumerated()), id: \.offset) { index, paragraph in
                (Text(paragraph).foregroundStyle(color)
                    + Text(index == paragraphs.count - 1 ? saying.map { " " + $0 } ?? "" : "").foregroundStyle(Theme.secondaryText))
                    .font(AppFont.font(14)).lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
