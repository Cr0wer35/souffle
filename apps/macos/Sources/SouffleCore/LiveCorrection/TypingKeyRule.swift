/// Ce qu'une touche dit à la correction en direct. Seule une frappe fait lire la ligne : déplacer le curseur sur un
/// texte, ou y coller quelque chose, n'est pas y taper, et rien ne doit partir pour autant.
public enum TypingKeyRule {
    public enum Kind: Sendable {
        case typing
        /// ⌘S, Échap : ni le texte ni le curseur ne changent.
        case neutral
        /// Flèches, début, fin, pages, touches F ; ⌘ ou ⌃ tenus (⌘V, ⌘Z, ⌃N…) : le curseur a pu changer de ligne, ou du
        /// texte arriver sans être tapé.
        case other
    }

    /// `characters` : `NSEvent.charactersIgnoringModifiers`.
    public static func kind(characters: String?, flags: UInt64) -> Kind {
        if let scalar = characters?.unicodeScalars.first, functionKeys.contains(scalar.value), scalar.value != forwardDelete {
            return .other
        }
        if flags & (command | control) == 0 { return .typing }
        return characters?.lowercased() == "s" && flags & AcceptKeyRule.modifierMask == command ? .neutral : .other
    }

    /// La plage Unicode privée où AppKit range les touches sans caractère (`NSUpArrowFunctionKey` et suivantes).
    private static let functionKeys: ClosedRange<UInt32> = 0xF700...0xF8FF
    /// `NSDeleteFunctionKey` : elle modifie le texte, comme la touche Retour arrière.
    private static let forwardDelete: UInt32 = 0xF728
    static let command: UInt64 = 0x0010_0000
    static let control: UInt64 = 0x0004_0000
}
