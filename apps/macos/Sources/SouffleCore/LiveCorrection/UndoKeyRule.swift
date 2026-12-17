/// ⌘Z, vu par l'observateur passif juste après une correction automatique. Reconnu par son caractère, jamais par son
/// code : en AZERTY, le code de la touche Z du QWERTY (6) donne « w », et ⌘W ferme la fenêtre (vérifié avec la
/// disposition « French » de macOS, 2026-12-12).
public enum UndoKeyRule {
    /// ⌘ seul : ⌘⇧Z rétablit, il n'annule pas. Verr. Maj ne compte pas.
    public static func isUndo(characters: String?, flags: UInt64) -> Bool {
        characters?.lowercased() == "z" && flags & AcceptKeyRule.modifierMask == commandMask
    }

    static let commandMask: UInt64 = 0x0010_0000
}
