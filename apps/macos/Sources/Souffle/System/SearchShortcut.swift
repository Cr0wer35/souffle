import Carbon
import SouffleCore

/// Le raccourci qui ouvre la recherche depuis n'importe quelle app. ⌘K par défaut (Mathis, 2026-12-12). Jamais
/// ⌥ Espace : sur un clavier français, il tape l'espace insécable.
enum SearchShortcut: String, CaseIterable {
    case commandK, shiftCommandSpace, controlOptionSpace

    static var stored: SearchShortcut {
        get { SearchShortcut(rawValue: UserDefaults.standard.string(forKey: "searchShortcut") ?? "") ?? .commandK }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "searchShortcut") }
    }

    var label: String { keys.label }

    /// Touche physique (même place en AZERTY et en QWERTY pour K et Espace).
    var keys: KeyCombination {
        switch self {
        case .commandK: KeyCombination(keyCode: UInt16(kVK_ANSI_K), modifiers: .command, key: "K")
        case .shiftCommandSpace: KeyCombination(keyCode: UInt16(kVK_Space), modifiers: [.shift, .command], key: "Espace")
        case .controlOptionSpace: KeyCombination(keyCode: UInt16(kVK_Space), modifiers: [.control, .option], key: "Espace")
        }
    }
}
