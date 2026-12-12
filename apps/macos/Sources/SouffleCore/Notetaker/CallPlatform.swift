/// Service d'appel reconnu par le Notetaker. Valeur brute courte : elle est écrite telle quelle sur disque.
public enum CallPlatform: String, Codable, Sendable, CaseIterable {
    case zoom
    case meet
    case teams
    case slackHuddle = "slack_huddle"

    /// Nom montré dans l'offre et dans l'onglet Réunions.
    public var displayName: String {
        switch self {
        case .zoom: "Zoom"
        case .meet: "Google Meet"
        case .teams: "Microsoft Teams"
        case .slackHuddle: "Huddle Slack"
        }
    }
}
