import SouffleCore
import SwiftUI

/// Le panneau de la correction en direct : la suggestion (le paragraphe tapé, mots retirés barrés, mots ajoutés en
/// citron, et le geste qui l'applique), la carte courte d'un mot souligné, ou un court avis. Carte claire : fond blanc
/// et ombre, jamais de barre colorée sur le bord (règle de `packages/design/AGENTS.md`).
struct SuggestionView: View {
    enum Content {
        /// `changes` : plages UTF-16 dans `original`, le paragraphe tel qu'il a été tapé.
        case suggestion(original: String, changes: [TextEdit], hint: AcceptHint)
        /// Au survol d'un mot souligné : « envoi → envoie · conjugaison », puis le geste qui corrige.
        case change(from: String, to: String, category: String?, hint: AcceptHint)
        /// Après une acceptation que l'app a refusée : « Copié — collez avec ⌘V ».
        case notice(String)
        /// Un texte sélectionné : ses changements, ou ce qui les entoure s'il est long.
        case selection(SelectionCorrection, hint: AcceptHint)
    }

    /// Le geste montré pour appliquer : Tab tant que le tap existe, sinon la touche de correction (jamais celle de
    /// la dictée).
    enum AcceptHint {
        case tab
        case gesture(CorrectionGesture)

        var keyLabel: String {
            switch self {
            case .tab: "⇥"
            case .gesture(let gesture): gesture.label
            }
        }
    }

    /// Place laissée autour de la carte pour son ombre.
    static let shadowMargin: CGFloat = 18
    /// Largeur maximale de la vue, ombre comprise : une carte de 420 pt.
    static let maxWidth: CGFloat = 420 + 2 * shadowMargin
    private static let radius: CGFloat = 14
    /// Au-delà, la carte sortirait de l'écran.
    private static let maxLines = 22
    private static let removedBackground = Color(hex: 0xFDE8E6)

    let content: Content
    /// Clic droit sur la carte d'un mot souligné.
    var neverCorrect: () -> Void = {}
    /// La touche dessinée s'enfonce (la démonstration des Réglages).
    var isPressed = false

    var body: some View {
        Group {
            switch content {
            case .suggestion(let original, let changes, let hint):
                suggestion(original, changes: changes, hint: hint)
            case .change(let from, let to, let category, let hint):
                change(from: from, to: to, category: category, hint: hint)
                    .contextMenu { Button("Ne plus corriger «\u{00A0}\(from)\u{00A0}»", action: neverCorrect) }
            case .selection(let correction, let hint):
                let excerpt = correction.excerpt
                suggestion(excerpt.text, changes: excerpt.changes, hint: hint,
                           verb: excerpt.isPartial ? "appliquer les \(correction.changes.count) corrections" : "appliquer")
            case .notice(let message):
                Text(message)
                    .font(AppFont.font(13, .medium))
                    .foregroundStyle(Theme.ink)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: Self.radius))
        .overlay(RoundedRectangle(cornerRadius: Self.radius).stroke(Theme.border))
        .shadow(color: Theme.lime950.opacity(0.10), radius: 16, y: 6)
        .padding(Self.shadowMargin)
    }

    private func suggestion(_ original: String, changes: [TextEdit], hint: AcceptHint, verb: String = "appliquer") -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(Self.inlineDiff(original, changes))
                .font(AppFont.font(14))
                .lineSpacing(3)
                .foregroundStyle(Theme.ink)
                .lineLimit(Self.maxLines)
                .fixedSize(horizontal: false, vertical: true)
            gesture(hint, verb)
        }
    }

    private func change(from: String, to: String, category: String?, hint: AcceptHint) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(Self.changeLine(from: from, to: to, category: category))
                .font(AppFont.font(14))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            gesture(hint, "corriger")
        }
    }

    private func gesture(_ hint: AcceptHint, _ verb: String) -> some View {
        HStack(spacing: 6) {
            Keycap(label: hint.keyLabel, pressed: isPressed)
            Text(verb)
                .font(AppFont.font(12, .medium))
                .foregroundStyle(Theme.secondaryText)
        }
    }

    /// « envoi → envoie · conjugaison » : le mot tapé en gris, le mot corrigé en citron et en semi-gras, la catégorie
    /// en gris, plus petite.
    private static func changeLine(from: String, to: String, category: String?) -> AttributedString {
        var typed = AttributedString(from)
        typed.foregroundColor = Theme.secondaryText
        var arrow = AttributedString(" → ")
        arrow.foregroundColor = Theme.secondaryText
        var corrected = AttributedString(to)
        corrected.font = AppFont.font(14, .semibold)
        corrected.backgroundColor = Theme.lime200
        var line = typed + arrow + corrected
        if let category {
            var label = AttributedString(" · \(category)")
            label.font = AppFont.font(12, .medium)
            label.foregroundColor = Theme.secondaryText
            line += label
        }
        return line
    }

    /// Le paragraphe tapé, chaque changement montré en place : le texte retiré barré sur rouge pâle, puis le texte
    /// ajouté en citron et en semi-gras.
    private static func inlineDiff(_ original: String, _ changes: [TextEdit]) -> AttributedString {
        let text = original as NSString
        var result = AttributedString()
        var position = 0
        for change in changes where change.utf16Range.lowerBound >= position && change.utf16Range.upperBound <= text.length {
            let range = change.utf16Range
            result += AttributedString(text.substring(with: NSRange(location: position, length: range.lowerBound - position)))
            if !range.isEmpty {
                var removed = AttributedString(text.substring(with: NSRange(range)))
                removed.strikethroughStyle = .single
                removed.foregroundColor = Theme.secondaryText
                removed.backgroundColor = removedBackground
                result += removed
                if !change.replacement.isEmpty { result += AttributedString("\u{202F}") }
            }
            if !change.replacement.isEmpty {
                var added = AttributedString(change.replacement)
                added.font = AppFont.font(14, .semibold)
                added.backgroundColor = Theme.lime200
                result += added
            }
            position = range.upperBound
        }
        result += AttributedString(text.substring(from: position))
        return result
    }
}
