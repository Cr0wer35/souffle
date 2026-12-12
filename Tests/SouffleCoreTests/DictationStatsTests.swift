import Foundation
import Testing
@testable import SouffleCore

@Suite("DictationStats")
struct DictationStatsTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
        return calendar
    }()

    private func date(_ day: Int, _ hour: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
    }

    private func record(_ day: Int, _ hour: Int, words: Int, latency: Int? = nil) -> DictationRecord {
        DictationRecord(date: date(day, hour), appName: "Notes", words: words, latencyMs: latency)
    }

    @Test func emptyHistoryGivesSevenEmptyDays() {
        let stats = DictationStats(records: [], now: date(11, 15), calendar: calendar)
        #expect(stats.wordsThisWeek == 0)
        #expect(stats.days.count == 7)
        #expect(stats.days.allSatisfy { $0.words == 0 })
        #expect(stats.medianLatencyMs == nil)
    }

    @Test func countsOnlyTheLastSevenDays() {
        let records = [record(11, 10, words: 20), record(9, 9, words: 5), record(5, 12, words: 7), record(4, 23, words: 100)]
        let stats = DictationStats(records: records, now: date(11, 15), calendar: calendar)
        #expect(stats.wordsThisWeek == 32) // 5 → 11 décembre : le 4 est exclu
        #expect(stats.dictationsThisWeek == 3)
        #expect(stats.days.last?.words == 20)
        #expect(stats.days.first?.words == 7)
    }

    @Test func medianLatency() {
        let odd = [record(11, 9, words: 1, latency: 900), record(11, 10, words: 1, latency: 500), record(11, 11, words: 1, latency: 700)]
        #expect(DictationStats(records: odd, now: date(11, 15), calendar: calendar).medianLatencyMs == 700)
        let even = odd + [record(11, 12, words: 1, latency: 1100)]
        #expect(DictationStats(records: even, now: date(11, 15), calendar: calendar).medianLatencyMs == 800)
    }
}

@Suite("DictationRecord")
struct DictationRecordTests {
    @Test("Records saved before text was kept still decode")
    func decodesWithoutText() throws {
        let json = #"[{"id":"7E3F7C4A-2B1D-4C8E-9F00-1A2B3C4D5E6F","date":0,"appName":"Notes","words":3,"latencyMs":900}]"#
        let records = try JSONDecoder().decode([DictationRecord].self, from: Data(json.utf8))
        #expect(records.first?.text == nil)
        #expect(records.first?.words == 3)
    }

    @Test("withoutText keeps everything but the text")
    func strip() {
        let record = DictationRecord(date: Date(timeIntervalSince1970: 0), appName: "Mail", words: 2, latencyMs: 500, text: "Bonjour Paul")
        let stripped = record.withoutText()
        #expect(stripped.text == nil)
        #expect(stripped.id == record.id && stripped.words == 2 && stripped.appName == "Mail")
    }
}
