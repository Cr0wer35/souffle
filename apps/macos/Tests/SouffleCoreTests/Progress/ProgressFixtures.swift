import Foundation
import SouffleCore
import Testing

/// Dates, jours et totaux des suites de la progression envoyée au compte.
enum Fixture {
    static let paris: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
        return calendar
    }()

    static let salt = Data(repeating: 7, count: 32)
    static let accountA = UUID(uuidString: "00000000-0000-0000-0000-00000000000A")!
    static let accountB = UUID(uuidString: "00000000-0000-0000-0000-00000000000B")!

    /// « 2026-12-11T09:00:00 », heure de Paris.
    static func at(_ text: String) -> Date {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = paris.timeZone
        formatter.formatOptions = [.withFullDate, .withTime, .withColonSeparatorInTime, .withDashSeparatorInDate]
        return formatter.date(from: text)!
    }

    static func day(_ text: String) -> DayKey { DayKey(text: text)! }

    static func total(_ account: UUID = accountA, epoch: Int = 0, words: Int = 0, dictations: Int = 0,
                      days: [String: ProgressCounts] = [:], olderDays: [ProgressTotal.Run] = [], apps: Int = 0,
                      badges: [String: Date] = [:]) -> ProgressTotal {
        ProgressTotal(account: account, epoch: epoch, salt: salt, words: words, dictations: dictations, days: days,
                      olderDays: olderDays, apps: apps, badges: badges)
    }

    static func counts(_ words: Int, _ dictations: Int) -> ProgressCounts {
        ProgressCounts(words: words, dictations: dictations)
    }
}

extension ProgressLedger {
    /// Le corps du prochain lot à envoyer ; nil si le prochain pas n'est pas un envoi.
    mutating func nextBody() -> ProgressBatchBody? {
        if case .send(let body) = nextStep() { return body }
        return nil
    }

    mutating func requireBody() throws -> ProgressBatchBody {
        let body = nextBody()
        return try #require(body)
    }

    /// Envoie tout, le serveur répondant `total` à chaque lot.
    mutating func sendAll(answering total: ProgressTotal) -> [ProgressBatchBody] {
        var bodies: [ProgressBatchBody] = []
        while let body = nextBody() {
            bodies.append(body)
            sent(body.id, total: total)
        }
        return bodies
    }
}
