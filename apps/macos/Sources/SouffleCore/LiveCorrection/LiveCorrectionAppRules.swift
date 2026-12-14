/// Le choix de l'utilisateur pour une app : « Jamais », ou l'un des modes proposés.
public enum AppChoice: Equatable, Hashable, Sendable {
    case never
    case mode(CorrectionMode)

    /// Ce qu'enregistrent les préférences : « never » ou le nom du mode.
    public var storedValue: String {
        switch self {
        case .never: "never"
        case .mode(let mode): mode.rawValue
        }
    }

    public init?(storedValue: String) {
        if storedValue == "never" {
            self = .never
        } else if let mode = CorrectionMode(offeredValue: storedValue) {
            self = .mode(mode)
        } else {
            return nil
        }
    }
}

/// Dans quelles apps la correction en direct lit et envoie ce qui est tapé, et de quelle façon.
/// Vérifié sur l'app au premier plan, avant toute lecture d'accessibilité.
public struct LiveCorrectionAppRules: Sendable, Equatable {
    /// Choix de l'utilisateur, par identifiant d'app (minuscules).
    public let choices: [String: AppChoice]
    /// Le mode des apps sans choix.
    public let defaultMode: CorrectionMode

    public init(choices: [String: AppChoice] = [:], defaultMode: CorrectionMode = .default) {
        self.choices = Dictionary(choices.map { ($0.key.lowercased(), $0.value) }, uniquingKeysWith: { _, last in last })
        self.defaultMode = defaultMode
    }

    /// Le mode de cette app ; nil : rien n'y est lu (« Jamais », gestionnaire de mots de passe, Souffle, terminal ou
    /// éditeur de code sans choix, app inconnue).
    public func mode(for bundleID: String?) -> CorrectionMode? {
        guard let id = bundleID?.lowercased(), canChoose(for: id) else { return nil }
        switch choices[id] {
        case .never: return nil
        case .mode(let mode): return mode
        case nil: return AppCategory.matches(id, Self.offByDefault) ? nil : defaultMode
        }
    }

    public func isEnabled(bundleID: String?) -> Bool {
        mode(for: bundleID) != nil
    }

    /// Ce que les réglages montrent pour cette app.
    public func choice(for bundleID: String?) -> AppChoice {
        mode(for: bundleID).map(AppChoice.mode) ?? .never
    }

    /// Faux pour les gestionnaires de mots de passe, les fenêtres de mot de passe de macOS et Souffle : jamais lus,
    /// aucun choix ne les ouvre.
    public func canChoose(for bundleID: String?) -> Bool {
        guard let id = bundleID?.lowercased() else { return false }
        return id != Self.souffle && !AppCategory.matches(id, Self.alwaysBlocked)
    }

    /// Appliquer une suggestion relit le champ : seulement dans l'app pour laquelle elle a été faite, si elle est
    /// toujours permise. Une autre app au premier plan (activée entre le Tab et la notification) n'est jamais lue.
    public func allowsAccept(frontmostBundleID: String?, suggestionBundleID: String?) -> Bool {
        guard let frontmost = frontmostBundleID?.lowercased(), frontmost == suggestionBundleID?.lowercased() else {
            return false
        }
        return isEnabled(bundleID: frontmost)
    }

    /// Les champs de Souffle (titres de réunions, recherches, dictionnaire) : des noms et des mots à chercher, pas de
    /// la prose à corriger.
    private static let souffle = "com.cr0wer35.souffle"

    /// Gestionnaires de mots de passe, et fenêtres où macOS demande un mot de passe : jamais lus, quel que soit le
    /// réglage.
    public static let alwaysBlocked = [
        "com.1password.", "com.agilebits.onepassword", "com.apple.passwords", "com.apple.keychainaccess",
        "com.bitwarden.", "com.dashlane.", "com.lastpass.", "com.callpod.keepermac", "com.keepersecurity.", "org.keepassxc.",
        "org.keepassx.", "me.proton.pass", "me.proton.authenticator", "com.nordsec.nordpass", "in.sinew.enpass", "com.sibersystems.",
        "com.markmcguill.strongbox", "pw.buttercup.", "net.antelle.keeweb", "com.hicknhacksoftware.macpass", "io.ente.auth",
        "com.outercorner.secrets",
        "com.apple.securityagent", "com.apple.loginwindow", "com.apple.localauthentication.",
    ]

    /// Terminaux et éditeurs de code : on y tape des commandes et du code, pas de la prose. Activables à la main.
    /// Les assistants IA restent actifs : on y écrit de la prose.
    public static let offByDefault = AppCategory.terminals + AppCategory.codeEditors
}
