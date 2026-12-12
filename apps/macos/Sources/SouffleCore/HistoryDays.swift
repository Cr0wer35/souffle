import Foundation

/// L'historique rangé par jour local, du plus récent au plus ancien, pour l'onglet Historique.
public enum HistoryDays {
    public struct Day: Equatable, Sendable, Identifiable {
        public let day: DayKey
        /// Les dictées du jour, la plus récente d'abord.
        public let records: [DictationRecord]
        public var id: DayKey { day }
    }

    /// `matching` : texte cherché, sans tenir compte de la casse ni des accents ; vide = tout.
    /// Une dictée sans texte gardé ne répond qu'à une recherche sur le nom de son app.
    public static func group(_ records: [DictationRecord], calendar: Calendar, matching query: String = "") -> [Day] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let kept = needle.isEmpty ? records : records.filter { matches($0, needle) }
        let byDay = Dictionary(grouping: kept) { DayKey($0.date, calendar: calendar) }
        return byDay.keys.sorted(by: >).map { key in
            Day(day: key, records: byDay[key, default: []].sorted { $0.date > $1.date })
        }
    }

    private static func matches(_ record: DictationRecord, _ needle: String) -> Bool {
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        return [record.text, record.appName].compactMap { $0 }.contains { $0.range(of: needle, options: options) != nil }
    }
}
