import Foundation

/// Le calendrier d'activité de la Progression : une colonne par semaine, du lundi au dimanche, la plus récente à
/// droite et arrêtée à aujourd'hui (pas de case pour les jours à venir).
public struct ActivityCalendar: Equatable, Sendable {
    public struct Cell: Equatable, Sendable {
        public let day: DayKey
        public let words: Int
        /// Nombre de dictées du jour ; nil quand il n'est pas connu (jours d'avant le comptage par jour).
        public let dictations: Int?
        /// 0 sans mot ; de 1 à 4 selon le quartile des jours actifs de la grille, 4 pour les plus remplis.
        public let level: Int
    }

    /// De la semaine la plus ancienne à la semaine en cours ; chaque semaine commence un lundi.
    public let weeks: [[Cell]]

    /// `weeks` : nombre de colonnes, semaine en cours comprise (au moins une).
    public init(words: [DayKey: Int], dictations: [DayKey: Int] = [:], weeks count: Int, now: Date, calendar: Calendar) {
        let days = Self.days(weeks: max(1, count), now: now, calendar: calendar)
        let quartiles = Quartiles(days.compactMap { words[$0] }.filter { $0 > 0 })
        let cells = days.map { day in
            let dayWords = words[day] ?? 0
            return Cell(day: day, words: dayWords, dictations: dictations[day], level: quartiles.level(of: dayWords))
        }
        weeks = stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0..<min($0 + 7, cells.count)]) }
    }

    /// Les jours de la grille, du lundi de la première semaine à aujourd'hui. Compté de midi en midi : un changement
    /// d'heure ne saute ni ne double aucun jour.
    private static func days(weeks: Int, now: Date, calendar: Calendar) -> [DayKey] {
        let noon = DayKey(now, calendar: calendar).noon(calendar: calendar)
        // `weekday` va de 1 (dimanche) à 7 (samedi), quel que soit le premier jour de la semaine du calendrier.
        let daysSinceMonday = (calendar.component(.weekday, from: noon) + 5) % 7
        let first = -(daysSinceMonday + 7 * (weeks - 1))
        return (first...0).map { DayKey(calendar.date(byAdding: .day, value: $0, to: noon) ?? noon, calendar: calendar) }
    }
}

/// Seuils des quartiles des jours actifs : sous le premier, niveau 1 ; à partir du troisième, niveau 4.
private struct Quartiles {
    let first: Int
    let second: Int
    let third: Int

    init(_ activeWords: [Int]) {
        let sorted = activeWords.sorted()
        func at(_ quarter: Int) -> Int { sorted.isEmpty ? 0 : sorted[sorted.count * quarter / 4] }
        first = at(1)
        second = at(2)
        third = at(3)
    }

    func level(of words: Int) -> Int {
        if words <= 0 { return 0 }
        if words < first { return 1 }
        if words < second { return 2 }
        if words < third { return 3 }
        return 4
    }
}
