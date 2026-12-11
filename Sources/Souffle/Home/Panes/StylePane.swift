import SouffleCore
import SwiftUI

/// Style : le ton de la mise en forme, par famille d'apps.
struct StylePane: View {
    let model: HomeModel

    var body: some View {
        let shown = model.revealedTab == .style
        VStack(alignment: .leading, spacing: 22) {
            PaneHeader(title: "Style",
                       subtitle: "Souffle reconnaît l’app où vous écrivez et adapte le ton. Dans le terminal, l’éditeur de code et les assistants IA, il garde vos mots techniques tels quels.")
                .reveal(shown)
            ForEach(Array(AppStyle.tonable.enumerated()), id: \.element) { index, style in
                VStack(alignment: .leading, spacing: 10) {
                    Text(style.title).font(AppFont.font(15, .semibold))
                    HStack(spacing: 10) {
                        ForEach(Tone.allCases, id: \.self) { tone in
                            ToneCard(tone: tone, selected: model.tones[style] == tone) { model.setTone(tone, for: style) }
                        }
                    }
                }
                .reveal(shown, order: index + 1)
            }
        }
    }
}

private struct ToneCard: View {
    let tone: Tone
    let selected: Bool
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            VStack(alignment: .leading, spacing: 6) {
                Text(tone.label).font(AppFont.font(13, .semibold)).foregroundStyle(Theme.ink)
                Text(tone.example).font(AppFont.font(12)).foregroundStyle(Theme.secondaryText)
                    .lineLimit(2).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 78, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 16).fill(selected ? Theme.lime50 : .white))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(selected ? Theme.lime400 : Theme.border, lineWidth: selected ? 1.5 : 1))
            .overlay(alignment: .topTrailing) {
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 15)).foregroundStyle(Theme.lime600)
                        .padding(10)
                        .transition(.scale(scale: 0.3).combined(with: .opacity))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.15), value: selected)
    }
}
