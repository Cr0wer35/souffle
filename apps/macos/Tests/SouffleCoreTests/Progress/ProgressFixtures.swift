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

    /// Le jour où les suites tournent : midi à Paris, le 18 décembre 2026.
    static let now = at("2026-12-18T12:00:00")

    /// Un calendrier de la Région du Mac, à l'heure de Paris.
    static func calendar(_ identifier: Calendar.Identifier) -> Calendar {
        var calendar = Calendar(identifier: identifier)
        calendar.timeZone = paris.timeZone
        return calendar
    }

    /// progress.json lu au lancement, sans fichier de registre ni historique.
    static func migrated(_ file: String, calendar: Calendar = paris) throws -> ProgressLedger {
        try ProgressLedger.loaded(ledger: nil, legacy: Data(file.utf8), history: [], calendar: calendar, now: now)
    }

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
        if case .send(let body, _) = nextStep(now: Fixture.now) { return body }
        return nil
    }

    mutating func requireBody() throws -> ProgressBatchBody {
        let body = nextBody()
        return try #require(body)
    }

    /// Le serveur répond à l'effacement qui attend : le compte est au numéro `epoch`.
    mutating func answerErase(epoch: Int) {
        guard case .erase(let id) = nextStep(now: Fixture.now) else {
            Issue.record("no erase waiting")
            return
        }
        erased(id: id, epoch: epoch)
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
