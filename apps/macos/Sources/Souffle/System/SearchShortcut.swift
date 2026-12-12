import Carbon

/// Le raccourci qui ouvre la recherche depuis n'importe quelle app. ⌘K par défaut (Mathis, 2026-12-12). Jamais
/// ⌥ Espace : sur un clavier français, il tape l'espace insécable.
enum SearchShortcut: String, CaseIterable {
    case commandK, shiftCommandSpace, controlOptionSpace

    static var stored: SearchShortcut {
        get { SearchShortcut(rawValue: UserDefaults.standard.string(forKey: "searchShortcut") ?? "") ?? .commandK }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "searchShortcut") }
    }

    var label: String {
        switch self {
        case .commandK: "⌘K"
        case .shiftCommandSpace: "⇧⌘ Espace"
        case .controlOptionSpace: "⌃⌥ Espace"
        }
    }

    /// Touche physique (même place en AZERTY et en QWERTY pour K et Espace).
    var keyCode: UInt32 {
        switch self {
        case .commandK: UInt32(kVK_ANSI_K)
        case .shiftCommandSpace, .controlOptionSpace: UInt32(kVK_Space)
        }
    }

    var modifiers: UInt32 {
        switch self {
        case .commandK: UInt32(cmdKey)
        case .shiftCommandSpace: UInt32(shiftKey | cmdKey)
        case .controlOptionSpace: UInt32(controlKey | optionKey)
        }
    }
}
