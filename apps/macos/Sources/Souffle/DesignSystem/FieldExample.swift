import SwiftUI

extension Text {
    /// L'exemple d'un champ vide, plus pâle qu'une saisie : il ne doit pas passer pour un texte déjà écrit.
    static func fieldExample(_ text: String) -> Text {
        Text(verbatim: text).foregroundStyle(Theme.secondaryText.opacity(0.7))
    }
}
