import Foundation

/// Ce que l'app sait d'un processus à un instant : son identifiant, s'il utilise le micro, et, seulement
/// pour les apps qui l'utilisent, les titres de ses fenêtres et l'URL de l'onglet actif quand elle est exposée.
public struct CallSignal: Equatable, Sendable {
    public var bundleID: String
    public var usesMicrophone: Bool
    public var windowTitles: [String]
    public var url: String?

    public init(bundleID: String, usesMicrophone: Bool, windowTitles: [String] = [], url: String? = nil) {
        self.bundleID = bundleID
        self.usesMicrophone = usesMicrophone
        self.windowTitles = windowTitles
        self.url = url
    }
}

/// Un appel en cours, et l'app qui le porte.
public struct CallDetection: Equatable, Sendable {
    public enum Via: Equatable, Sendable {
        case app
        case browserTab
    }

    public var platform: CallPlatform
    /// Identifiant de l'app parente (jamais celui d'un processus auxiliaire).
    public var appBundleID: String
    public var via: Via

    public init(platform: CallPlatform, appBundleID: String, via: Via) {
        self.platform = platform
        self.appBundleID = appBundleID
        self.via = via
    }
}

/// Reconnaît un appel à partir des signaux des processus. Une app d'appel native compte dès qu'elle utilise
/// le micro ; un navigateur seulement si, en plus, un titre ou l'URL désigne un service d'appel connu.
public enum CallDetector {
    public static func detect(_ signals: [CallSignal]) -> CallDetection? {
        let active = signals.filter(\.usesMicrophone)
        if let native = active.lazy.compactMap(nativeCall).first { return native }
        return active.lazy.compactMap(browserCall).first
    }

    /// Une app d'appel native ou un navigateur, ou l'un de leurs processus auxiliaires : les apps dont la détection
    /// regarde le micro.
    public static func isCallCapable(_ bundleID: String) -> Bool {
        let parent = parentBundleID(bundleID)
        return nativeApps[parent] != nil || isBrowser(parent)
    }

    /// Identifiant de l'app parente d'un processus auxiliaire (« com.google.Chrome.helper » → « com.google.chrome »),
    /// en minuscules.
    public static func parentBundleID(_ bundleID: String) -> String {
        var id = bundleID.lowercased()
        for suffix in helperSuffixes where id.hasSuffix(suffix) {
            id.removeLast(suffix.count)
            break
        }
        return id
    }

    private static func nativeCall(_ signal: CallSignal) -> CallDetection? {
        let parent = parentBundleID(signal.bundleID)
        guard let platform = nativeApps[parent] else { return nil }
        return CallDetection(platform: platform, appBundleID: parent, via: .app)
    }

    private static func browserCall(_ signal: CallSignal) -> CallDetection? {
        let parent = parentBundleID(signal.bundleID)
        guard isBrowser(parent) else { return nil }
        let texts = signal.windowTitles + [signal.url].compactMap { $0 }
        guard let platform = texts.lazy.compactMap(platform(in:)).first else { return nil }
        return CallDetection(platform: platform, appBundleID: parent, via: .browserTab)
    }

    private static func isBrowser(_ parent: String) -> Bool {
        browsers.contains { parent.hasPrefix($0) }
    }

    /// Service désigné par un titre de fenêtre ou une URL, s'il y en a un.
    static func platform(in text: String) -> CallPlatform? {
        let lowered = text.lowercased()
        if [meetCodePattern, meetNamePattern].contains(where: { lowered.range(of: $0, options: .regularExpression) != nil }) { return .meet }
        return webPatterns.first { pattern in pattern.markers.contains { lowered.contains($0) } }?.platform
    }

    /// Code d'une réunion Meet (« abc-defg-hij »), dans l'URL ou dans le titre « Meet - abc-defg-hij ».
    private static let meetCodePattern = #"(meet\.google\.com/|meet\s*[-–]\s*)[a-z]{3}-[a-z]{4}-[a-z]{3}"#

    /// Une réunion de l'agenda montre son nom à la place : « Meet - Point hebdo ». Seulement en tête du titre.
    private static let meetNamePattern = #"^meet\s+[-–—]\s+\S"#

    private static let webPatterns: [(platform: CallPlatform, markers: [String])] = [
        (.teams, ["teams.microsoft.com", "teams.live.com", "teams.cloud.microsoft"]),
        (.slackHuddle, ["app.slack.com/huddle"]),
        (.zoom, ["zoom.us/wc", "app.zoom.us/wc"]),
    ]

    /// Apps d'appel natives, par identifiant d'app parente en minuscules.
    private static let nativeApps: [String: CallPlatform] = [
        "us.zoom.xos": .zoom,
        "com.microsoft.teams2": .teams,
        "com.microsoft.teams": .teams,
        "com.tinyspeck.slackmacgap": .slackHuddle,
    ]

    /// Préfixes d'identifiants de navigateurs, en minuscules.
    private static let browsers = [
        "com.google.chrome", "com.apple.safari", "company.thebrowser.browser",
        "com.microsoft.edgemac", "com.brave.browser", "org.mozilla.firefox",
    ]

    /// Processus auxiliaires qui jouent ou enregistrent le son à la place de l'app (navigateurs, Teams).
    private static let helperSuffixes = [".helper", ".modulehost"]
}
