/// Où chercher le rectangle du curseur. L'accessibilité refuse souvent une plage vide : on mesure la sélection si
/// elle existe, sinon le caractère qui suit le curseur, sinon celui qui le précède (curseur en fin de texte).
public enum CaretRect {
    /// Les plages UTF-16 à essayer, dans l'ordre ; vide si le champ est vide ou sans curseur (`kCFNotFound`).
    public static func probes(selectionLocation: Int, selectionLength: Int, textLength: Int) -> [Range<Int>] {
        guard selectionLocation >= 0 else { return [] }
        if selectionLength > 0 { return [selectionLocation..<(selectionLocation + selectionLength)] }
        let cursor = min(selectionLocation, textLength)
        var probes: [Range<Int>] = []
        if cursor < textLength { probes.append(cursor..<(cursor + 1)) }
        if cursor > 0 { probes.append((cursor - 1)..<cursor) }
        return probes
    }
}
