import Foundation
import SouffleCore
import SwiftUI

extension ScreenRenderer {
    /// La carte d'un texte sélectionné : court, long, et l'avis pendant la relecture.
    static func renderSelectionCards(to directory: URL) throws {
        let short = ("- Claire prépare la présentation et les invitation\n- Karim réserve la salle\n- On se retrouve a 14 h",
                     "- Claire prépare la présentation et les invitations\n- Karim réserve la salle\n- On se retrouve à 14 h")
        let filler = "Nous avons passé trois jours à la montagne avec toute la famille, et le temps est resté au beau fixe. "
        let long = ("\(filler)Les enfants on appris à skier. \(filler)\nLe soir, on jouaient aux cartes près du feu. \(filler)\(filler)\nOn y retournera surement l’an prochain.",
                    "\(filler)Les enfants ont appris à skier. \(filler)\nLe soir, on jouait aux cartes près du feu. \(filler)\(filler)\nOn y retournera sûrement l’an prochain.")
        for (name, sample) in [("short", short), ("long", long)] {
            guard case .lines(let lines) = SelectionLines.read(sample.0, start: 0, in: sample.0),
                  case .corrected(let correction) = lines.outcome(of: CorrectionReply(shouldCorrect: true, corrected: numbered(sample.1)),
                                                                  style: .mail, extras: [], rewrites: false) else { continue }
            try writePiece(SuggestionView(content: .selection(correction, hint: .gesture(.rightOption))),
                           name: "correction-selection-\(name)", to: directory, width: SuggestionView.maxWidth)
        }
        try writePiece(SuggestionView(content: .notice(SelectionCorrector.workingNotice)), name: "correction-selection-working",
                       to: directory, width: SuggestionView.maxWidth)
    }

    private static func numbered(_ text: String) -> String {
        text.split(separator: "\n").enumerated().map { "[\($0.offset + 1)] \($0.element)" }.joined(separator: "\n")
    }
}
