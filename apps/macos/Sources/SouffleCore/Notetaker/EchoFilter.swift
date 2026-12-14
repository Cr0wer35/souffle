import Foundation

/// Sans casque, le micro entend les haut-parleurs : ce que disent les autres est transcrit une seconde fois, comme dit
/// par « Moi » (premier vrai Meet, 2026-12-14 : les trois quarts de leurs mots). Ce filtre retire ces répétitions des
/// passages du micro. Il agit à la lecture : la transcription reste entière sur disque.
///
/// Un écho est une suite d'au moins trois mots que les autres disent au même moment. Chaque mot des autres n'en efface
/// qu'un : redire ce qui vient d'être dit reste. Sans écho net dans la réunion (casque), rien n'est touché.
public enum EchoFilter {
    /// En dessous, deux personnes ont pu dire la même chose (« oui », « d'accord »).
    private static let shortestRun = 3
    /// Écart accepté entre le passage du micro et celui des autres.
    private static let toleranceMs = 2_000
    /// Part des mots des autres que le micro doit avoir entendue pour parler d'écho.
    private static let echoShare = 0.4
    /// Au-delà, un reste entre deux échos est une vraie phrase.
    private static let longestMisheard = 3

    public static func withoutEcho(_ segments: [TranscriptSegment]) -> [TranscriptSegment] {
        var others = segments.filter { $0.source == .system }.map(OtherSegment.init)
        let spoken = others.reduce(0) { $0 + $1.words.count }
        guard spoken > 0 else { return segments }

        var echoed = 0
        let filtered = segments.map { segment -> TranscriptSegment? in
            guard segment.source == .microphone else { return segment }
            return clean(segment, others: &others, echoed: &echoed)
        }
        guard Double(echoed) >= Double(spoken) * echoShare else { return segments }
        return filtered.compactMap { $0 }
    }

    /// Le passage sans ses échos, nil s'il n'en reste rien. Les mots des autres reconnus sont marqués comme pris.
    private static func clean(_ segment: TranscriptSegment, others: inout [OtherSegment], echoed: inout Int) -> TranscriptSegment? {
        let mine = Word.split(segment.text)
        var heard: [HeardWord] = []
        for (index, other) in others.enumerated()
        where other.startMs <= segment.endMs + toleranceMs && other.endMs >= segment.startMs - toleranceMs {
            heard += other.words.indices.filter { !other.taken.contains($0) }
                .map { HeardWord(key: other.words[$0].key, segment: index, word: $0) }
        }
        let runs = commonRuns(mine.map(\.key), heard.map(\.key), mine.indices, heard.indices)
        guard !runs.isEmpty else { return segment }

        var kept = Array(repeating: true, count: mine.count)
        for run in runs {
            for offset in 0..<run.length {
                kept[run.mine + offset] = false
                let word = heard[run.heard + offset]
                others[word.segment].taken.insert(word.word)
            }
            echoed += run.length
        }
        for rest in misheard(mine.map(\.key), heard.map(\.key), around: runs) {
            for index in rest { kept[index] = false }
        }
        let text = zip(mine, kept).filter(\.1).map(\.0.text).joined(separator: " ")
        guard text.contains(where: { $0.isLetter || $0.isNumber }) else { return nil }
        var cleaned = segment
        cleaned.text = text
        return cleaned
    }

    private struct Run {
        var mine: Int
        var heard: Int
        var length: Int
    }

    /// Les suites de mots communes, la plus longue d'abord, puis de chaque côté, dans le même ordre des deux côtés.
    private static func commonRuns(_ mine: [String], _ heard: [String], _ mineRange: Range<Int>, _ heardRange: Range<Int>) -> [Run] {
        guard let longest = longestRun(mine, heard, mineRange, heardRange), longest.length >= shortestRun else { return [] }
        return commonRuns(mine, heard, mineRange.lowerBound..<longest.mine, heardRange.lowerBound..<longest.heard)
            + [longest]
            + commonRuns(mine, heard, (longest.mine + longest.length)..<mineRange.upperBound,
                         (longest.heard + longest.length)..<heardRange.upperBound)
    }

    /// La première des plus longues : l'écho vient avant celui qui répète.
    private static func longestRun(_ mine: [String], _ heard: [String], _ mineRange: Range<Int>, _ heardRange: Range<Int>) -> Run? {
        var best: Run?
        var previous = Array(repeating: 0, count: heardRange.count + 1)
        for i in mineRange {
            var current = previous
            current[0] = 0
            for (column, j) in heardRange.enumerated() {
                let length = mine[i] == heard[j] ? previous[column] + 1 : 0
                current[column + 1] = length
                if length > best?.length ?? 0 { best = Run(mine: i - length + 1, heard: j - length + 1, length: length) }
            }
            previous = current
        }
        return best
    }

    /// Les quelques mots qui restent autour d'un écho et ressemblent à ce que les autres disent à cet endroit : les mêmes,
    /// mal entendus.
    private static func misheard(_ mine: [String], _ heard: [String], around runs: [Run]) -> [Range<Int>] {
        guard let first = runs.first, let last = runs.last else { return [] }
        let before = min(first.mine, first.heard)
        let after = min(mine.count - last.mine - last.length, heard.count - last.heard - last.length)
        var rests = [(mine: 0..<first.mine, heard: (first.heard - before)..<first.heard),
                     (mine: (last.mine + last.length)..<mine.count,
                      heard: (last.heard + last.length)..<(last.heard + last.length + after))]
        for (run, next) in zip(runs, runs.dropFirst()) {
            rests.append((mine: (run.mine + run.length)..<next.mine, heard: (run.heard + run.length)..<next.heard))
        }
        return rests.filter { rest in
            (1...longestMisheard).contains(rest.mine.count) && (1...longestMisheard).contains(rest.heard.count)
                && alike(mine[rest.mine].joined(), heard[rest.heard].joined())
        }.map(\.mine)
    }

    /// Deux tiers de lettres communes, dans le même ordre.
    private static func alike(_ a: String, _ b: String) -> Bool {
        let common = a.count - Array(a).difference(from: Array(b)).insertions.count
        return 3 * common >= a.count + b.count
    }

    private struct HeardWord {
        let key: String
        let segment: Int
        let word: Int
    }

    private struct OtherSegment {
        let startMs: Int
        let endMs: Int
        let words: [Word]
        /// Les mots déjà reconnus dans le micro.
        var taken: Set<Int> = []

        init(_ segment: TranscriptSegment) {
            (startMs, endMs, words) = (segment.startMs, segment.endMs, Word.split(segment.text))
        }
    }

    private struct Word {
        var text: String
        /// Lettres et chiffres seuls, sans accent ni majuscule : ce qui se compare.
        let key: String

        /// Une ponctuation isolée (« ? », « : ») reste avec le mot d'avant.
        static func split(_ text: String) -> [Word] {
            text.split(whereSeparator: \.isWhitespace).reduce(into: []) { words, part in
                let key = part.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
                    .lowercased().filter { $0.isLetter || $0.isNumber }
                if key.isEmpty, !words.isEmpty {
                    words[words.count - 1].text += "\u{00A0}" + part
                } else {
                    words.append(Word(text: String(part), key: key))
                }
            }
        }
    }
}
