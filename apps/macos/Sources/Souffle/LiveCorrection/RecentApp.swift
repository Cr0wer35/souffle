import Foundation

/// Une app où l'on a tapé récemment, pour lui choisir un mode dans Réglages › Correction.
struct RecentApp: Codable, Equatable, Identifiable {
    static let limit = 12

    let bundleID: String
    let name: String
    let lastSeen: Date

    var id: String { bundleID }

    /// `app` passe en tête de la liste ; la plus ancienne sort au-delà de `limit`.
    static func record(_ app: RecentApp, in list: [RecentApp]) -> [RecentApp] {
        let others = list.filter { $0.bundleID.lowercased() != app.bundleID.lowercased() }
        return Array(([app] + others).prefix(limit))
    }
}
