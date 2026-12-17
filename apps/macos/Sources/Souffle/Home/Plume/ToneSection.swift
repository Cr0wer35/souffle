import SouffleCore
import SwiftUI

/// Plume › Ton : le ton de la mise en forme, par famille d'apps.
struct ToneSection: View {
    let model: HomeModel

    var body: some View {
        let shown = model.revealedTab == .plume
        VStack(alignment: .leading, spacing: PaneLayout.headerSpacing) {
            PlumeSection.tone.description.reveal(shown)
            ForEach(Array(AppStyle.tonable.enumerated()), id: \.element) { index, style in
                TitledSection(style.title, icon: style.icon) {
                    HStack(spacing: 10) {
                        ForEach(Tone.allCases, id: \.self) { tone in
                            ChoiceCard(title: tone.label, detail: tone.example(in: style), selected: model.tones[style] == tone) {
                                model.setTone(tone, for: style)
                            }
                        }
                    }
                }
                .reveal(shown, order: index + 1)
            }
        }
    }
}

private extension AppStyle {
    var icon: LineIcon {
        switch self {
        case .message: .bubble
        case .mail: .mail
        case .document, .neutral: .report
        case .technical: .code
        }
    }
}
