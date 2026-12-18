import Foundation

/// Un jour calendaire local, « 2026-12-11 ». Stocké tel quel : un jour où l'on a dicté reste ce jour-là, même si
/// le fuseau horaire change ensuite.
public struct DayKey: Hashable, Codable, Comparable, Sendable, CustomStringConvertible {
    public let year: Int
    public let month: Int
    public let day: Int

    public init(_ date: Date, calendar: Calendar) {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        year = parts.year ?? 0
        month = parts.month ?? 0
        day = parts.day ?? 0
    }

    init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// Midi ce jour-là : une date sûre pour l'afficher ou compter des jours, loin des changements d'heure.
    public func noon(calendar: Calendar) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? Date()
    }

    public func previous(calendar: Calendar) -> DayKey {
        let noon = noon(calendar: calendar)
        return DayKey(calendar.date(byAdding: .day, value: -1, to: noon) ?? noon, calendar: calendar)
    }

    public var description: String { String(format: "%04d-%02d-%02d", year, month, day) }

    public static func < (lhs: DayKey, rhs: DayKey) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    /// « 2026-12-11 », comme le fichier de progression et le serveur l'écrivent ; nil pour tout autre texte.
    public init?(text: String) {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        self.init(year: parts[0], month: parts[1], day: parts[2])
    }

    /// Ce jour et les `count - 1` suivants.
    func run(of count: Int, calendar: Calendar) -> [DayKey] {
        let noon = noon(calendar: calendar)
        return (0..<max(0, count)).map { DayKey(calendar.date(byAdding: .day, value: $0, to: noon) ?? noon, calendar: calendar) }
    }

    // Codé en chaîne « AAAA-MM-JJ » : lisible dans le fichier de progression.
    public init(from decoder: Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let day = DayKey(text: text) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Bad day \(text)"))
        }
        self = day
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }
}

/// Jours consécutifs avec au moins une dictée, jusqu'à aujourd'hui ; ou jusqu'à hier, la journée n'étant pas finie.
public enum Streak {
    public static func days(_ active: Set<DayKey>, now: Date, calendar: Calendar) -> Int {
        var day = DayKey(now, calendar: calendar)
        if !active.contains(day) { day = day.previous(calendar: calendar) }
        var count = 0
        while active.contains(day) {
            count += 1
            day = day.previous(calendar: calendar)
        }
        return count
    }

    /// La plus longue suite de jours consécutifs avec une dictée, toutes périodes confondues.
    public static func longest(_ active: Set<DayKey>, calendar: Calendar) -> Int {
        var longest = 0
        var current = 0
        var previous: DayKey?
        for day in active.sorted() {
            current = previous == day.previous(calendar: calendar) ? current + 1 : 1
            longest = max(longest, current)
            previous = day
        }
        return longest
    }

    /// Les 7 derniers jours, du plus ancien à aujourd'hui, et pour chacun s'il compte une dictée.
    public static func week(_ active: Set<DayKey>, now: Date, calendar: Calendar) -> [(day: DayKey, active: Bool)] {
        var days = [DayKey(now, calendar: calendar)]
        while days.count < 7 { days.insert(days[0].previous(calendar: calendar), at: 0) }
        return days.map { ($0, active.contains($0)) }
    }

    /// Vrai si la série d'hier attend la dictée d'aujourd'hui : la mascotte s'endort.
    public static func isWaiting(_ active: Set<DayKey>, now: Date, calendar: Calendar) -> Bool {
        let today = DayKey(now, calendar: calendar)
        return !active.contains(today) && active.contains(today.previous(calendar: calendar))
    }
}
