import Foundation

/// Les changements refusés (Échap) ou rendus (⌘Z) : la ligne est redemandée à chaque pause, ils n'y reviennent pas.
/// Le mot est laissé tel quel, même si le modèle propose ensuite autre chose. Sa ligne se reconnaît à son champ, au
/// texte qui précède le mot et au mot qui le suit : ailleurs, il reste proposé. Limite : corriger à la main l'un des deux
/// le fait proposer de nouveau. En mémoire seulement.
struct RefusedChanges: Sendable {
    private struct Refusal: Equatable, Sendable {
        let field: FieldSnapshot.Key
        /// Le début de la ligne, jusqu'au changement compris.
        let start: String
        /// nil : le changement finissait la ligne, on ne sait pas ce qui vient après.
        let nextWord: String?

        /// La même ligne, peut-être continuée : le mot suivant a pu être refusé à moitié tapé.
        func isSameLine(as other: Refusal) -> Bool {
            guard field == other.field, start == other.start else { return false }
            guard let nextWord, let now = other.nextWord else { return true }
            return now.hasPrefix(nextWord)
        }
    }

    private static let limit = 100
    /// Du plus ancien au plus récent.
    private var refusals: [Refusal] = []
    /// Le champ de la dernière lecture : toute suggestion en vient.
    private var field: FieldSnapshot.Key?

    /// À chaque lecture. Un champ vidé (message envoyé) attend un nouveau texte : ses refus ne valent plus.
    mutating func fieldRead(_ field: FieldSnapshot) {
        self.field = field.key
        if field.text.allSatisfy(\.isWhitespace) { refusals.removeAll { $0.field == field.key } }
    }

    mutating func remember(_ suggestion: LiveCorrectionMachine.Suggestion) {
        for refusal in suggestion.diff.changes.compactMap({ refusal(of: $0, in: suggestion.block) }) {
            refusals.removeAll { $0 == refusal }
            refusals.append(refusal)
        }
        if refusals.count > Self.limit { refusals.removeFirst(refusals.count - Self.limit) }
    }

    func contains(_ change: TextEdit, in block: TextBlock) -> Bool {
        guard let refusal = refusal(of: change, in: block) else { return false }
        return refusals.contains { $0.isSameLine(as: refusal) }
    }

    /// nil : un ajout au tout début de la ligne, que rien ne distingue d'un autre.
    private func refusal(of change: TextEdit, in block: TextBlock) -> Refusal? {
        guard let field else { return nil }
        let line = block.text as NSString
        let start = line.substring(to: change.utf16Range.upperBound).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !start.isEmpty else { return nil }
        let rest = line.substring(from: change.utf16Range.upperBound)
        return Refusal(field: field, start: start, nextWord: rest.split(whereSeparator: \.isWhitespace).first.map(String.init))
    }
}
