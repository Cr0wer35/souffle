import SwiftUI

/// La suggestion de correction en direct : le paragraphe corrigé, les mots changés surlignés en citron,
/// et le geste qui l'accepte. Noir et citron, comme la pastille de dictée.
struct SuggestionView: View {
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

    let corrected: String
    /// Plages UTF-16 dans `corrected`.
    let highlights: [Range<Int>]
    let hint: AcceptHint

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(highlighted)
                .font(AppFont.font(14))
                .lineSpacing(3)
                .foregroundStyle(Color(white: 0.96))
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                Keycap(hint.keyLabel)
                Text("accepter").padding(.trailing, 8)
                Keycap("Échap")
                Text("ignorer")
            }
            .font(AppFont.font(11, .medium))
            .foregroundStyle(Theme.muted)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.ink))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.08)))
        .padding(1)
    }

    /// Le texte corrigé, découpé aux bords des plages changées.
    private var highlighted: AttributedString {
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

private struct Keycap: View {
    let label: String

    init(_ label: String) {
        self.label = label
    }

    var body: some View {
        Text(label)
            .foregroundStyle(Color(white: 0.9))
            .padding(.horizontal, 6)
            .frame(height: 18)
            .background(RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(0.12)))
    }
}
