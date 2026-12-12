import SouffleCore
import SwiftUI

/// Plume › Ton : le ton de la mise en forme, par famille d'apps.
struct ToneSection: View {
    let model: HomeModel

    var body: some View {
        let shown = model.revealedTab == .plume
        VStack(alignment: .leading, spacing: 22) {
            PlumeSection.tone.description.reveal(shown)
            ForEach(Array(AppStyle.tonable.enumerated()), id: \.element) { index, style in
                VStack(alignment: .leading, spacing: 10) {
                    Text(style.title).font(AppFont.font(15, .semibold))
                    HStack(spacing: 10) {
                        ForEach(Tone.allCases, id: \.self) { tone in
                            ChoiceCard(title: tone.label, detail: tone.example, selected: model.tones[style] == tone) {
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
