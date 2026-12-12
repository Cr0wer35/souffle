/// Ton de la mise en forme, choisi d'après l'app au premier plan.
public enum AppStyle: String, Codable, CodingKeyRepresentable, Sendable {
    /// Terminaux, éditeurs de code, assistants IA : on y dicte des consignes et des termes techniques.
    case technical
    /// Messageries : court et naturel.
    case message
    /// E-mail : soigné, en paragraphes.
    case mail
    /// Notes et documents : prose claire, listes si on énumère.
    case document
    /// App inconnue (navigateur compris) : neutre, le texte autour du curseur guide le ton.
    case neutral

    public static func forApp(bundleID: String?) -> AppStyle {
        guard let bundleID = bundleID?.lowercased() else { return .neutral }
        return table.first { prefixes in prefixes.value.contains { bundleID.hasPrefix($0) } }?.key ?? .neutral
    }

    /// Éditeurs de code dont Cmd+C sans sélection copie la ligne courante : on ne peut pas y lire la sélection
    /// par une copie sans risquer de prendre cette ligne pour une sélection.
    public static func copiesLineWithoutSelection(bundleID: String?) -> Bool {
        guard let bundleID = bundleID?.lowercased() else { return false }
        return ["com.microsoft.vscode", "com.todesktop.", "com.google.antigravity", "dev.zed.", "com.jetbrains.",
                "com.sublimetext.", "com.apple.dt.xcode", "com.exafunction.windsurf"].contains { bundleID.hasPrefix($0) }
    }

    /// Consigne donnée à Claude pour ce style.
    public var instruction: String {
        switch self {
        case .technical:
            "Technical app (terminal, code editor or AI assistant): the speaker is usually writing a prompt or a technical note. Keep commands, file names, code identifiers and technical terms exactly as said. Plain sentences, no greeting, no markdown unless dictated."
        case .message:
            "Messaging app: casual and short, like a typed chat message. No greeting or sign-off unless dictated; no full stop after a single short sentence."
        case .mail:
            "E-mail: polished and well punctuated, with paragraphs. Keep a greeting or sign-off only if dictated."
        case .document:
            "Notes or document: clear prose; turn clearly enumerated items into a list."
        case .neutral:
            "Unknown app: neutral tone; follow the register of the text around the cursor."
        }
    }

    /// Préfixes d'identifiants d'app (en minuscules). Un préfixe couvre les variantes (bêta, Insiders…).
    private static let table: [AppStyle: [String]] = [
        .technical: [
            "com.apple.terminal", "com.googlecode.iterm2", "dev.warp.", "com.mitchellh.ghostty", "net.kovidgoyal.kitty",
            "org.alacritty", "com.github.wez.wezterm", "com.stablyai.orca", "com.microsoft.vscode", "com.todesktop.",
            "com.google.antigravity", "dev.zed.", "com.apple.dt.xcode", "com.jetbrains.", "com.sublimetext.",
            "com.anthropic.claudefordesktop", "com.openai.", "com.exafunction.windsurf",
        ],
        .message: [
            "com.tinyspeck.slackmacgap", "com.apple.mobilesms", "net.whatsapp.", "ru.keepcoder.telegram",
            "org.telegram.", "com.hnc.discord", "org.whispersystems.signal", "com.microsoft.teams",
            "com.facebook.archon", "com.facebook.messenger",
        ],
        .mail: [
            "com.apple.mail", "com.microsoft.outlook", "com.readdle.smartemail", "com.superhuman.",
            "com.mimestream.", "com.google.gmail", "it.bloop.airmail",
        ],
        .document: [
            "com.apple.notes", "notion.id", "md.obsidian", "com.apple.iwork.pages", "com.microsoft.word",
            "net.shinyfrog.bear", "com.apple.textedit", "com.lukilabs.lukiapp", "com.agiletortoise.drafts",
        ],
    ]
}
