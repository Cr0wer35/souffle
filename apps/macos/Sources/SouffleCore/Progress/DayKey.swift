import Foundation

/// Un jour calendaire local, « 2026-12-11 ». Stocké tel quel : un jour où l'on a dicté reste ce jour-là, même si
/// le fuseau horaire change ensuite. Toujours du calendrier grégorien, dans le fuseau du calendrier donné : un Mac réglé
/// en calendrier bouddhiste ou japonais écrit les jours comme le serveur les compte.
public struct DayKey: Hashable, Codable, Comparable, Sendable, CustomStringConvertible {
    public let year: Int
    public let month: Int
    public let day: Int

    public init(_ date: Date, calendar: Calendar) {
        let parts = Self.gregorian(like: calendar).dateComponents([.year, .month, .day], from: date)
        year = parts.year ?? 0
        month = parts.month ?? 0
        day = parts.day ?? 0
    }

    init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// Un jour écrit par une version d'avant dans `calendar` (bouddhiste, japonais…), en grégorien. L'ère n'était pas
    /// gardée : `era`. Nil pour un jour qui n'existe pas dans ce calendrier et cette ère.
    init?(written: DayKey, calendar: Calendar, era: Int) {
        let parts = DateComponents(era: era, year: written.year, month: written.month, day: written.day, hour: 12)
        guard let noon = calendar.date(from: parts) else { return nil }
        let back = calendar.dateComponents([.era, .year, .month, .day], from: noon)
        guard back.era == era, back.year == written.year, back.month == written.month, back.day == written.day else {
            return nil
        }
        self.init(noon, calendar: calendar)
    }

    /// Midi ce jour-là : une date sûre pour l'afficher ou compter des jours, loin des changements d'heure.
    public func noon(calendar: Calendar) -> Date {
        Self.gregorian(like: calendar).date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? Date()
    }

    public func previous(calendar: Calendar) -> DayKey {
        let gregorian = Self.gregorian(like: calendar)
        let noon = noon(calendar: gregorian)
        return DayKey(gregorian.date(byAdding: .day, value: -1, to: noon) ?? noon, calendar: gregorian)
    }

    /// Le calendrier grégorien du fuseau de `calendar`.
    private static func gregorian(like calendar: Calendar) -> Calendar {
        guard calendar.identifier != .gregorian else { return calendar }
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        return gregorian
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

    /// Ce jour et les `count - 1` suivants, du calendrier grégorien comme le serveur les compte. En arithmétique
    /// entière : des années de jours se déroulent à chaque dictée, après le collage.
    func run(of count: Int) -> [DayKey] {
        let first = dayNumber
        return (0..<max(0, count)).map { DayKey(dayNumber: first + $0) }
    }

    /// Jours depuis le 1er mars de l'an 0 (algorithme « days from civil » de Howard Hinnant).
    private var dayNumber: Int {
        let year = month <= 2 ? self.year - 1 : self.year
        let era = (year >= 0 ? year : year - 399) / 400
        let yearOfEra = year - era * 400
        let dayOfYear = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        return era * 146_097 + yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
    }

    private init(dayNumber: Int) {
        let era = (dayNumber >= 0 ? dayNumber : dayNumber - 146_096) / 146_097
        let dayOfEra = dayNumber - era * 146_097
        let yearOfEra = (dayOfEra - dayOfEra / 1_460 + dayOfEra / 36_524 - dayOfEra / 146_096) / 365
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let shiftedMonth = (5 * dayOfYear + 2) / 153
        let month = shiftedMonth + (shiftedMonth < 10 ? 3 : -9)
        self.init(year: yearOfEra + era * 400 + (month <= 2 ? 1 : 0), month: month,
                  day: dayOfYear - (153 * shiftedMonth + 2) / 5 + 1)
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
