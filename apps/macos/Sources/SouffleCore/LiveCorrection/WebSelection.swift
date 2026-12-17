import Foundation

/// Où est la sélection d'une page web. Dans Chromium, ni le champ ni ses morceaux ne le disent dès qu'elle passe d'un
/// paragraphe, ou d'un style, à l'autre (mesuré le 2026-12-14) ; mais le texte sélectionné, lui, est juste, aux sauts de
/// ligne près. On le cherche donc dans le texte du champ.
public enum WebSelection {
    /// `fieldLocation` : le début que donne le champ, qui compte les lettres et une partie seulement des sauts de ligne : la
    /// vraie place est entre les deux comptes. `reported` : les places que donnent les morceaux, qui départagent deux places
    /// possibles sans jamais suffire. nil : introuvable, ou encore un doute ; rien n'est alors à remplacer.
    /// Les sauts de ligne des deux bouts n'en font pas partie.
    public static func place(of selectedText: String, in value: String, fieldLocation: Int?, reported: [Range<Int>]) -> Range<Int>? {
        let wanted = Letters(selectedText).units, field = Letters(value)
        guard !wanted.isEmpty, wanted.count <= field.units.count else { return nil }
        var found: [Range<Int>] = []
        for start in 0...(field.units.count - wanted.count) where field.units[start] == wanted[0] {
            let place = field.offsets[start]..<(field.offsets[start + wanted.count - 1] + 1)
            guard fieldLocation.map({ (start...place.lowerBound).contains($0) }) ?? true,
                  field.units[start..<(start + wanted.count)].elementsEqual(wanted) else { continue }
            found.append(place)
        }
        if found.count > 1 { found = found.filter(reported.contains) }
        return found.count == 1 ? found[0] : nil
    }

    /// Un texte sans ce que la page compte, ou donne, un jour sur deux : sauts de ligne, images, espaces de largeur nulle.
    private struct Letters {
        private(set) var units: [UInt16] = []
        /// La place de chaque unité dans le texte entier.
        private(set) var offsets: [Int] = []

        init(_ text: String) {
            for (offset, unit) in text.utf16.enumerated() where !Self.isSkipped(unit) {
                units.append(unit)
                offsets.append(offset)
            }
        }

        private static func isSkipped(_ unit: UInt16) -> Bool {
            unit == 0xFFFC || unit == 0x200B || Unicode.Scalar(unit).map(CharacterSet.newlines.contains) ?? false
        }
    }
}
