import Foundation

/// Combien de temps garder les réunions. `days == nil` : jusqu'à ce que l'utilisateur les supprime.
public struct RetentionPolicy: Codable, Hashable, Sendable {
    public var days: Int?

    public static let keepUntilDeleted = RetentionPolicy(days: nil)
    /// Les durées proposées dans les Réglages, en jours (plan, décision du 2026-12-12).
    public static let choices: [RetentionPolicy] = [.keepUntilDeleted] + [30, 90, 365].map { RetentionPolicy(days: $0) }

    public init(days: Int?) {
        self.days = days
    }

    /// Réunions à supprimer : commencées il y a plus de `days` jours. Jamais une réunion en cours d'enregistrement.
    public func expired(_ meetings: [MeetingSummary], now: Date) -> [UUID] {
        guard let days else { return [] }
        let limit = now.addingTimeInterval(-Double(days) * 86_400)
        return meetings.filter { $0.status != .recording && $0.startedAt < limit }.map(\.id)
    }

    /// Supprime les réunions expirées. Chaque suppression est complète (`MeetingStore.delete`).
    @discardableResult
    public func purge(_ store: any MeetingStore, now: Date) async throws -> PurgeResult {
        let meetings = try await store.list()
        let ids = expired(meetings, now: now)
        for id in ids {
            try await store.delete(id)
        }
        return PurgeResult(deleted: ids.count, remaining: meetings.count - ids.count)
    }
}

/// Ce qu'une purge a supprimé et ce qui reste.
public struct PurgeResult: Equatable, Sendable {
    public let deleted: Int
    public let remaining: Int

    public init(deleted: Int, remaining: Int) {
        self.deleted = deleted
        self.remaining = remaining
    }

    /// Notetaker allumé, la purge repasse toutes les 24 h ; éteint, tant qu'il reste des réunions à faire expirer.
    public func purgeAgain(notetakerOn: Bool) -> Bool {
        notetakerOn || remaining > 0
    }
}
