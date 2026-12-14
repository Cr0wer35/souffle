/// Une combinaison de touches choisie par la personne (« ⌃⌥J »), déclarée à macOS : rien n'écoute le clavier.
/// Une combinaison prise par Souffle n'arrive plus aux autres apps : deux modificateurs au moins, dont ⌘ ou ⌃.
public struct KeyCombination: Codable, Hashable, Sendable {
    public enum Refusal: Error, Equatable, Sendable {
        case needsTwoModifiers
        /// Échap, Retour, Tab, les flèches : elles n'ont pas de nom court, et chacune a déjà son rôle.
        case unusableKey
        case taken
    }

    public struct Modifiers: OptionSet, Codable, Hashable, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }

        public static let control = Modifiers(rawValue: 1 << 0)
        public static let option = Modifiers(rawValue: 1 << 1)
        public static let shift = Modifiers(rawValue: 1 << 2)
        public static let command = Modifiers(rawValue: 1 << 3)

        /// Le signe de chacun, son drapeau dans un événement, et son bit pour `RegisterEventHotKey` ; dans l'ordre où
        /// macOS les écrit.
        static let all: [(modifier: Modifiers, sign: String, flag: UInt, carbon: UInt32)] = [
            (.control, "⌃", 0x0004_0000, 0x1000), (.option, "⌥", 0x0008_0000, 0x0800),
            (.shift, "⇧", 0x0002_0000, 0x0200), (.command, "⌘", 0x0010_0000, 0x0100),
        ]

        /// Les bits de `RegisterEventHotKey` ; ceux qui disent « touche de fonction » ou « pavé » ne comptent pas.
        public init(carbon: UInt32) {
            self = Self.all.reduce(into: []) { if carbon & $1.carbon != 0 { $0.insert($1.modifier) } }
        }

        /// Les drapeaux d'un événement ; côté, fn et Verr. Maj ne comptent pas.
        init(flags: UInt) {
            self = Self.all.reduce(into: []) { if flags & $1.flag != 0 { $0.insert($1.modifier) } }
        }
    }

    /// La touche physique.
    public let keyCode: UInt16
    public let modifiers: Modifiers
    /// Le nom de la touche sur ce clavier, au moment du choix.
    public let key: String

    public init(keyCode: UInt16, modifiers: Modifiers, key: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.key = key
    }

    /// Ce que la personne vient de taper, si Souffle peut le prendre. `character` : celui de la touche seule, sans
    /// modificateur. `taken` : les autres raccourcis de Souffle, et ceux de macOS.
    public static func typed(keyCode: UInt16, character: String?, flags: UInt,
                             taken: [KeyCombination] = []) -> Result<KeyCombination, Refusal> {
        guard let key = name(of: character) else { return .failure(.unusableKey) }
        let modifiers = Modifiers(flags: flags)
        let count = Modifiers.all.filter { modifiers.contains($0.modifier) }.count
        guard count >= 2, !modifiers.isDisjoint(with: [.command, .control]) else { return .failure(.needsTwoModifiers) }
        let isTaken = taken.contains { $0.keyCode == keyCode && $0.modifiers == modifiers }
            || macOSOwn.contains { $0.key == key && $0.modifiers == modifiers }
        return isTaken ? .failure(.taken) : .success(KeyCombination(keyCode: keyCode, modifiers: modifiers, key: key))
    }

    public var label: String {
        let signs = Modifiers.all.filter { modifiers.contains($0.modifier) }.map(\.sign).joined()
        return signs + (key.count > 3 ? "\u{00A0}" : "") + key
    }

    public var carbonModifiers: UInt32 {
        Modifiers.all.filter { modifiers.contains($0.modifier) }.reduce(0) { $0 | $1.carbon }
    }

    public func matches(keyCode: UInt16, flags: UInt) -> Bool {
        keyCode == self.keyCode && Modifiers(flags: flags) == modifiers
    }

    /// Rétablir, verrouiller l'écran, fermer la session : jamais pris, même si macOS l'accepte.
    private static let macOSOwn: [(key: String, modifiers: Modifiers)] = [
        ("Z", [.shift, .command]), ("Q", [.control, .command]), ("Q", [.shift, .command]),
    ]

    /// « J », « É », « 5 », « Espace », « F5 » ; nil pour une touche qui n'écrit rien.
    private static func name(of character: String?) -> String? {
        guard let character, character.count == 1, let scalar = character.unicodeScalars.first else { return nil }
        if character == " " { return "Espace" }
        // NSF1FunctionKey à NSF20FunctionKey.
        if (0xF704...0xF717).contains(scalar.value) { return "F\(scalar.value - 0xF703)" }
        guard scalar.properties.generalCategory != .control, scalar.properties.generalCategory != .privateUse,
              !scalar.properties.isWhitespace else { return nil }
        return character.uppercased()
    }
}
