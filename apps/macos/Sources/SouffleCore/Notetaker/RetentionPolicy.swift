import Foundation

/// Combien de temps garder les réunions. `days == nil` : jusqu'à ce que l'utilisateur les supprime.
public struct RetentionPolicy: Codable, Equatable, Sendable {
    public var days: Int?

    public static let keepUntilDeleted = RetentionPolicy(days: nil)

    public init(days: Int?) {
        self.days = days
    }

    /// Réunions à supprimer : commencées il y a plus de `days` jours. Jamais une réunion en cours d'enregistrement.
    public func expired(_ meetings: [MeetingSummary], now: Date) -> [UUID] {
        guard let days else { return [] }
        let limit = now.addingTimeInterval(-Double(days) * 86_400)
        return meetings.filter { $0.status != .recording && $0.startedAt < limit }.map(\.id)
    }
}
