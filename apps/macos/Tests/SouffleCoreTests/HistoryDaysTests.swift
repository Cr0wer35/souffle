import Foundation
import SouffleCore
import Testing

@Suite("HistoryDays")
struct HistoryDaysTests {
    let paris: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
        return calendar
    }()

    func record(_ iso: String, _ text: String?, app: String = "Notes") -> DictationRecord {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = paris.timeZone
        formatter.formatOptions = [.withFullDate, .withTime, .withColonSeparatorInTime, .withDashSeparatorInDate]
        return DictationRecord(date: formatter.date(from: iso)!, appName: app, words: 3, latencyMs: nil, text: text)
    }

    @Test("Days newest first, dictations newest first, split at local midnight")
    func grouping() {
        let records = [record("2026-12-10T23:59:00", "veille"), record("2026-12-11T00:01:00", "minuit"),
                       record("2026-12-11T09:00:00", "matin")]
        let days = HistoryDays.group(records, calendar: paris)
        #expect(days.map(\.day.description) == ["2026-12-11", "2026-12-10"])
        #expect(days[0].records.map(\.text) == ["matin", "minuit"])
    }

    @Test("Search ignores case and accents, and matches the app name")
    func search() {
        let records = [record("2026-12-11T09:00:00", "Le café est prêt"), record("2026-12-11T10:00:00", "Rien", app: "Slack"),
                       record("2026-12-11T11:00:00", nil, app: "Mail")]
        #expect(HistoryDays.group(records, calendar: paris, matching: "CAFE").flatMap(\.records).map(\.text) == ["Le café est prêt"])
        #expect(HistoryDays.group(records, calendar: paris, matching: "slack").flatMap(\.records).count == 1)
        #expect(HistoryDays.group(records, calendar: paris, matching: "  ").flatMap(\.records).count == 3)
        #expect(HistoryDays.group(records, calendar: paris, matching: "absent").isEmpty)
    }
}
