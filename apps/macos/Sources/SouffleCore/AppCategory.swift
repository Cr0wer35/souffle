/// Familles d'apps reconnues par leur identifiant, partagées par le style de mise en forme, la lecture de la
/// sélection et la correction en direct. Préfixes en minuscules : un préfixe couvre les variantes (bêta, Insiders…).
public enum AppCategory {
    public static let terminals = [
        "com.apple.terminal", "com.googlecode.iterm2", "dev.warp.", "com.mitchellh.ghostty", "net.kovidgoyal.kitty",
        "org.alacritty", "io.alacritty", "com.github.wez.wezterm", "co.zeit.hyperterm", "com.stablyai.orca",
    ]

    /// Éditeurs de code : Cmd+C sans sélection y copie la ligne courante.
    public static let codeEditors = [
        "com.microsoft.vscode", "com.todesktop.", "com.google.antigravity", "dev.zed.", "com.apple.dt.xcode",
        "com.jetbrains.", "com.sublimetext.", "com.exafunction.windsurf",
    ]

    public static let aiAssistants = ["com.anthropic.claudefordesktop", "com.openai."]

    /// Vrai si l'identifiant (casse ignorée) commence par l'un des préfixes.
    public static func matches(_ bundleID: String?, _ prefixes: [String]) -> Bool {
        guard let id = bundleID?.lowercased() else { return false }
        return prefixes.contains { id.hasPrefix($0) }
    }
}
