import SwiftUI

/// Le panneau de la correction en direct : la suggestion (le paragraphe corrigé, les mots changés surlignés en
/// citron, le geste qui l'accepte), ou un court avis. Noir et citron, comme la pastille de dictée.
struct SuggestionView: View {
    enum Content {
        /// `highlights` : plages UTF-16 dans `corrected`.
        case suggestion(corrected: String, highlights: [Range<Int>], hint: AcceptHint)
        /// Après une acceptation que l'app a refusée : « Copié — collez avec ⌘V ».
        case notice(String)
    }

    /// Le geste montré pour accepter : Tab tant que le tap existe, sinon ⌥ droite.
    enum AcceptHint {
        case tab
        case rightOption

        var keyLabel: String {
            switch self {
            case .tab: "Tab"
            case .rightOption: "⌥ droite"
            }
        }
    }

    static let maxWidth: CGFloat = 420

    let content: Content

    var body: some View {
        Group {
            switch content {
            case .suggestion(let corrected, let highlights, let hint):
                suggestion(corrected, highlights: highlights, hint: hint)
            case .notice(let message):
                Text(message)
                    .font(AppFont.font(13, .medium))
                    .foregroundStyle(Color(white: 0.96))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.ink))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.08)))
        .padding(1)
    }

    private func suggestion(_ corrected: String, highlights: [Range<Int>], hint: AcceptHint) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(Self.highlighted(corrected, highlights))
                .font(AppFont.font(14))
                .lineSpacing(3)
                .foregroundStyle(Color(white: 0.96))
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                Keycap(label: hint.keyLabel)
                Text("accepter").padding(.trailing, 8)
                Keycap(label: "Échap")
                Text("ignorer")
            }
            .font(AppFont.font(11, .medium))
            .foregroundStyle(Theme.muted)
        }
    }

    /// Le texte corrigé, découpé aux bords des plages changées.
    private static func highlighted(_ corrected: String, _ highlights: [Range<Int>]) -> AttributedString {
        let text = corrected as NSString
        var result = AttributedString()
        var position = 0
        for range in highlights where range.lowerBound >= position && range.upperBound <= text.length {
            result += AttributedString(text.substring(with: NSRange(location: position, length: range.lowerBound - position)))
            var change = AttributedString(text.substring(with: NSRange(range)))
            change.foregroundColor = Theme.lime950
            change.backgroundColor = Theme.lime400
            result += change
            position = range.upperBound
        }
        result += AttributedString(text.substring(from: position))
        return result
    }
}
