/// Dans quelles apps la correction en direct lit et envoie ce qui est tapé.
/// Vérifié sur l'app au premier plan, avant toute lecture d'accessibilité.
public struct LiveCorrectionAppRules: Sendable, Equatable {
    /// Choix de l'utilisateur, par identifiant d'app (minuscules) : true pour activer, false pour couper.
    public let overrides: [String: Bool]

    public init(overrides: [String: Bool] = [:]) {
        self.overrides = Dictionary(overrides.map { ($0.key.lowercased(), $0.value) }, uniquingKeysWith: { _, last in last })
    }

    public func isEnabled(bundleID: String?) -> Bool {
        guard let id = bundleID?.lowercased() else { return false }
        if Self.matches(id, Self.alwaysBlocked) { return false }
        if let choice = overrides[id] { return choice }
        return !Self.matches(id, Self.offByDefault)
    }

    /// Gestionnaires de mots de passe : jamais lus, quel que soit le réglage.
    public static let alwaysBlocked = [
        "com.1password.", "com.agilebits.onepassword", "com.apple.passwords", "com.apple.keychainaccess",
        "com.bitwarden.", "com.dashlane.", "com.lastpass.", "com.callpod.keepermac", "org.keepassxc.",
    ]

    /// Terminaux et éditeurs de code : on y tape des commandes et du code, pas de la prose. Activables à la main.
    public static let offByDefault = [
        "com.apple.terminal", "com.googlecode.iterm2", "dev.warp.", "co.zeit.hyperterm", "io.alacritty",
        "org.alacritty", "net.kovidgoyal.kitty", "com.mitchellh.ghostty", "com.github.wez.wezterm",
        "com.stablyai.orca", "com.microsoft.vscode", "com.todesktop.", "com.google.antigravity", "dev.zed.",
        "com.apple.dt.xcode", "com.jetbrains.", "com.sublimetext.", "com.exafunction.windsurf",
    ]

    /// Préfixes en minuscules : un préfixe couvre les variantes (bêta, Insiders…).
    private static func matches(_ id: String, _ prefixes: [String]) -> Bool {
        prefixes.contains { id.hasPrefix($0) }
    }
}
