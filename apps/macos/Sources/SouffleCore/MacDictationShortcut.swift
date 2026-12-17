/// Le raccourci de la Dictée de macOS, lu dans ses réglages (`AppleSymbolicHotKeys`, entrée 164). Apple ne documente pas
/// ce format : dans le doute, la réponse est celle d'un Mac neuf, deux appuis sur fn.
public struct MacDictationShortcut: Equatable, Sendable {
    public static let entryName = "164"

    private enum Keys: Equatable { case off, modifiers(Int) }
    private static let fn = 0x80_0000, option = 0x8_0000, command = 0x10_0000
    private let keys: Keys

    /// `entry` : `{ enabled, value = { type, parameters } }` ; nil, jamais changé.
    public init(entry: [String: Any]?) {
        if let enabled = entry?["enabled"] as? Int, enabled == 0 {
            keys = .off
            return
        }
        let value = entry?["value"] as? [String: Any]
        // Deux appuis sur une touche : « modifier », la touche en premier. Une combinaison : « standard », en dernier.
        let parameters = value?["parameters"] as? [Int]
        switch value?["type"] as? String {
        case "modifier": keys = .modifiers(parameters?.first ?? Self.fn)
        case "standard": keys = .off // une combinaison de touches ne part pas avec une touche seule
        default: keys = .modifiers(Self.fn)
        }
    }

    public func starts(with key: DictationKey) -> Bool {
        guard case .modifiers(let mask) = keys else { return false }
        return switch key {
        case .fn: mask & Self.fn != 0
        case .rightOption: mask & Self.option != 0
        case .rightCommand: mask & Self.command != 0
        }
    }
}
