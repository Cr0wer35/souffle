import Foundation

/// Ce qu'il reste de la semaine gratuite, tel que le serveur le compte (`free_week` de `GET /v1/me`).
public struct FreeWeek: Decodable, Equatable, Sendable {
    /// À la dizaine : le serveur compte des secondes de parole, jamais les mots.
    public let wordsLeft: Int
    public let meetingSecondsLeft: Int
    /// nil tant que la semaine n'a pas commencé : elle commence à la première dictée.
    public let resetsAt: Date?

    public static let words = 1_000
    public static let meetingMinutes = 30
    public static let untouched = FreeWeek(wordsLeft: words, meetingSecondsLeft: meetingMinutes * 60, resetsAt: nil)

    public init(wordsLeft: Int, meetingSecondsLeft: Int, resetsAt: Date?) {
        self.wordsLeft = wordsLeft
        self.meetingSecondsLeft = meetingSecondsLeft
        self.resetsAt = resetsAt
    }

    /// Une semaine finie depuis que le compte a été lu est de nouveau entière.
    func at(_ now: Date) -> FreeWeek {
        guard let resetsAt, resetsAt <= now else { return self }
        return .untouched
    }

    public var wordsUsed: Int { max(0, Self.words - wordsLeft) }
    public var isUsedUp: Bool { wordsLeft <= 0 }
    /// Quatre cinquièmes sont passés : le moment de le dire.
    public var isRunningLow: Bool { wordsLeft <= Self.words / 5 }

    /// La ligne sous la barre de la semaine.
    public func caption(now: Date, calendar: Calendar = .current) -> String {
        guard isRunningLow, let end = end(now: now, calendar: calendar) else {
            return "\(Self.number(wordsUsed)) mots sur \(Self.number(Self.words)) cette semaine"
        }
        return isUsedUp ? "Semaine utilisée. \(end.restart)" : "Plus que \(wordsLeft)\u{00A0}mots jusqu’à \(end.name)"
    }

    /// Réglages › Compte.
    public func detail(now: Date, calendar: Calendar = .current) -> String {
        let offer = "Formule gratuite\u{00A0}: \(Self.number(Self.words)) mots et \(Self.meetingMinutes)\u{00A0}min de réunion par semaine."
        guard let end = end(now: now, calendar: calendar) else { return offer }
        let minutes = max(0, meetingSecondsLeft) / 60
        return "\(offer) Il vous reste \(Self.number(max(0, wordsLeft))) mots et \(minutes)\u{00A0}min jusqu’à \(end.name)."
    }

    /// Quand la semaine repart, dit comme on le dirait.
    public struct End: Equatable, Sendable {
        /// « jeudi », « demain », « 14 h 32 ».
        public let name: String
        /// « Elle repart jeudi. »
        public let restart: String
    }

    public func end(now: Date, calendar: Calendar = .current) -> End? {
        guard let resetsAt else { return nil }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: resetsAt)).day ?? 0
        if days <= 0 {
            let time = calendar.dateComponents([.hour, .minute], from: resetsAt)
            let name = "\(time.hour ?? 0)\u{00A0}h\u{00A0}\(String(format: "%02d", time.minute ?? 0))"
            return End(name: name, restart: "Elle repart à \(name).")
        }
        let name = days == 1 ? "demain" : Self.weekday(of: resetsAt, calendar) + (days >= 7 ? " prochain" : "")
        return End(name: name, restart: "Elle repart \(name).")
    }

    private static let french = Locale(identifier: "fr_FR")

    private static func weekday(of date: Date, _ calendar: Calendar) -> String {
        date.formatted(Date.FormatStyle(locale: french, calendar: calendar, timeZone: calendar.timeZone).weekday(.wide))
    }

    private static func number(_ value: Int) -> String {
        value.formatted(.number.locale(french))
    }
}
