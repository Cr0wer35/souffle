import Foundation

/// Les changements refusés (Échap) ou rendus (⌘Z) : la ligne est redemandée à chaque pause, ils n'y reviennent pas.
/// Un changement se reconnaît au début de sa ligne, jusqu'à lui compris : le même mot reste proposé ailleurs, et ici si
/// l'on réécrit ce qui le précède. En mémoire seulement.
struct RefusedChanges: Sendable {
    private static let limit = 100
    /// Du plus ancien au plus récent.
    private var lineStarts: [String] = []

    mutating func remember(_ suggestion: LiveCorrectionMachine.Suggestion) {
        for start in suggestion.diff.changes.compactMap({ Self.lineStart($0, in: suggestion.block) }) {
            lineStarts.removeAll { $0 == start }
            lineStarts.append(start)
        }
        if lineStarts.count > Self.limit { lineStarts.removeFirst(lineStarts.count - Self.limit) }
    }

    func contains(_ change: TextEdit, in block: TextBlock) -> Bool {
        Self.lineStart(change, in: block).map(lineStarts.contains) ?? false
    }

    /// nil : un ajout au tout début de la ligne, que rien ne distingue d'une autre.
    private static func lineStart(_ change: TextEdit, in block: TextBlock) -> String? {
        let start = (block.text as NSString).substring(to: change.utf16Range.upperBound)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return start.isEmpty ? nil : start
    }
}
