import Foundation
import SouffleCore

/// Ce qui a été dit, comparé à ce qui est écrit sur disque.
struct Verdict {
    var problems: [String] = []
    var summary = ""

    struct Expectation {
        var status: MeetingStatus = .transcribed
        /// Secondes perdues au plus, inscrites comme des trous (par source).
        var lostAtMost: Double = 0
        /// Mots de la fin qui peuvent manquer sans trou : un plantage perd ce qui n'était pas encore écrit.
        var tailMayMiss: Double = 0
        /// Secondes de trous au plus, pour une source où personne ne parle : un trou sans rien de perdu inquiète à tort.
        var silentGapsAtMost: Double = 0
        /// Secondes de trous, par source, quoi qu'il s'y soit dit : au moins pour un son qui n'a pas été capté, au plus
        /// quand rien ne s'est perdu.
        var gaps: ClosedRange<Double> = 0...(.infinity)
        /// Secondes entre l'arrêt et la réunion écrite.
        var closesWithin = 11.0
        var tokensAtMost = 40
        /// Fois où l'app a dit « Reconnexion ».
        var reconnectionsAtMost = Int.max
        /// Plusieurs réunions de suite : seules leurs notes sont vérifiées.
        var onlyNotes = false
    }

    static func of(_ record: MeetingRecord, heard: [FakeMac.Heard], startUptime: Double, expecting expected: Expectation) -> Verdict {
        var verdict = Verdict()
        if record.status != expected.status { verdict.problems.append("status \(record.status.rawValue), expected \(expected.status.rawValue)") }
        for source in TranscriptSource.allCases {
            let chunks = heard.filter { $0.source == source }
            let said = Dictionary(grouping: chunks, by: \.word).filter { $0.value.count == FakeMac.chunksPerWord }
                .mapValues { chunks in (chunks.map(\.uptime).min()! - startUptime) * 1000 }
            let segments = record.segments.filter { $0.source == source }
            let written = segments.flatMap { $0.text.split(separator: " ").compactMap { Int($0.dropFirst()) } }
            let gaps = record.gaps.filter { $0.source == source && $0.kind == .connection }
            let name = source == .microphone ? "mic" : "mac"

            let end = said.values.max() ?? 0
            let missing = said.filter { !written.contains($0.key) }
            let silent = missing.filter { word in
                !gaps.contains { Double($0.startMs) - 600 <= word.value && word.value <= Double($0.endMs) + 100 }
                    && word.value < end - expected.tailMayMiss * 1000
            }
            if !silent.isEmpty { verdict.problems.append("\(name): lost without a trace: \(ranges(silent.keys))") }
            let covered = said.filter { word in
                written.contains(word.key) && gaps.contains { Double($0.startMs) + 100 < word.value && word.value + 600 < Double($0.endMs) }
            }
            if !covered.isEmpty { verdict.problems.append("\(name): written, yet inside a gap: \(ranges(covered.keys))") }
            let gapSeconds = Double(gaps.reduce(0) { $0 + $1.endMs - $1.startMs }) / 1000
            if !expected.gaps.contains(gapSeconds) { verdict.problems.append("\(name): \(gapSeconds) s of gaps, expected \(expected.gaps)") }
            if said.isEmpty, gapSeconds > expected.silentGapsAtMost {
                verdict.problems.append("\(name): nobody spoke, yet \(gapSeconds) s of gaps, at most \(expected.silentGapsAtMost) expected")
            }
            let voices = Dictionary(grouping: segments.filter { $0.speakerIndex != nil }, by: { $0.speakerIndex! }).mapValues { segments in
                Set(segments.flatMap { $0.text.split(separator: " ").compactMap { Int($0.dropFirst()) } }.map { $0 / FakeMac.wordsPerVoice % 2 })
            }
            if let mixed = voices.first(where: { $0.value.count > 1 }) { verdict.problems.append("\(name): two people under voice \(mixed.key)") }
            let lost = Double(missing.count) / 2
            if lost > expected.lostAtMost + expected.tailMayMiss { verdict.problems.append("\(name): \(lost) s lost, at most \(expected.lostAtMost) expected") }
            let doubled = Dictionary(grouping: written, by: { $0 }).filter { $0.value.count > 1 }.keys
            if !doubled.isEmpty { verdict.problems.append("\(name): written twice: \(ranges(doubled))") }
            if written != written.sorted() { verdict.problems.append("\(name): words out of order") }
            let drift = segments.compactMap { segment -> Double? in
                guard let first = segment.text.split(separator: " ").first.flatMap({ Int($0.dropFirst()) }), let at = said[first] else { return nil }
                return abs(Double(segment.startMs) - at)
            }.max() ?? 0
            if drift > 700 { verdict.problems.append("\(name): a passage is dated \(Int(drift)) ms off") }
            verdict.summary += "\(name) \(written.count)/\(said.count) words, \(String(format: "%.1f", lost)) s lost, \(gaps.count) gaps\(gaps.isEmpty ? "" : " [" + gaps.map { String(format: "%.1f–%.1f", Double($0.startMs) / 1000, Double($0.endMs) / 1000) }.joined(separator: " ") + "]"), \(Int(drift)) ms off; "
        }
        return verdict
    }

    private static func ranges(_ words: some Sequence<Int>) -> String {
        var ranges: [ClosedRange<Int>] = []
        for word in words.sorted() {
            if let last = ranges.last, last.upperBound + 1 == word { ranges[ranges.count - 1] = last.lowerBound...word } else { ranges.append(word...word) }
        }
        return ranges.map { "w\($0.lowerBound)–w\($0.upperBound)" }.joined(separator: ", ")
    }
}
