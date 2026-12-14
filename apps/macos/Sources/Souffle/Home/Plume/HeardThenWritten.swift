import SwiftUI

/// Un exemple : ce qu'on dit, la mascotte qui écrit, ce qui est collé. `*mots*` : ce que Souffle a changé.
struct HeardThenWritten: View {
    let heard: String
    let written: String

    var body: some View {
        HStack(spacing: 14) {
            side("Vous dites", icon: .voice, text: AttributedString("«\u{00A0}\(heard)\u{00A0}»"), color: Theme.secondaryText)
            AnimationView(animation: .mascotWriting, playback: .loop).frame(width: 52, height: 52)
            side("Souffle écrit", icon: .text, text: Self.highlighted(written), color: Theme.ink)
        }
        .padding(18)
        .background(RoundedRectangle(cornerRadius: CardCorner.standard).fill(Theme.surface))
        .accessibilityElement(children: .combine)
    }

    private func side(_ title: String, icon: LineIcon, text: AttributedString, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            IconLabel(title, icon: icon, size: 13).font(AppFont.font(12, .semibold)).foregroundStyle(Theme.secondaryText)
            Text(text).font(AppFont.font(14)).foregroundStyle(color).lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private static func highlighted(_ text: String) -> AttributedString {
        text.split(separator: "*", omittingEmptySubsequences: false).enumerated().reduce(into: AttributedString()) { result, piece in
            var part = AttributedString(String(piece.element))
            if !piece.offset.isMultiple(of: 2) {
                part.font = AppFont.font(14, .semibold)
                part.backgroundColor = Theme.lime200
            }
            result += part
        }
    }
}
