import Foundation

/// Sans casque, le micro entend les haut-parleurs : ce que disent les autres est transcrit une seconde fois, comme dit
/// par « Moi » (premier vrai Meet, 2026-12-14 : les trois quarts de leurs mots). Ce filtre retire ces répétitions des
/// passages du micro. Il agit à la lecture : la transcription reste entière sur disque.
///
/// Un écho est une suite de mots que les autres disent au même moment : sur trois vrais Meet, il arrive en moyenne moins
/// d'une demi-seconde après eux, quand une réponse qui reprend leurs mots vient ensuite. Chaque mot des autres n'en efface
/// qu'un. Un passage n'est touché que si le micro entend aussi les autres ailleurs, dans les minutes qui l'entourent : au
/// casque, dire la même chose qu'eux au même moment ne prouve rien. Dans le doute, la répétition reste : deux fois la
/// même phrase gêne moins qu'une phrase perdue.
public enum EchoFilter {
    /// En dessous, deux personnes ont pu dire la même chose (« oui », « d'accord »).
    private static let shortestRun = 3
    /// Une suite aussi longue, au même moment, est un écho à elle seule. Plus courte, il faut qu'elle en accompagne une,
    /// ou qu'elle fasse la moitié du passage.
    private static let certainRun = 5
    /// Écart accepté entre un mot du micro et le même mot des autres.
    private static let toleranceMs = 800
    /// Seuls le début et la fin d'un passage sont connus ; l'heure d'un mot en est déduite, moins bien quand il est long.
    private static let toleranceShare = 0.15
    /// Part des mots des autres que le micro doit avoir entendue, autour du passage, pour parler d'écho.
    private static let echoShare = 0.4
    private static let aroundMs = 120_000
    /// Avec moins de mots des autres, cette part ne dit rien : toute la réunion est regardée, puis le passage est laissé.
    private static let enoughWords = 30
    /// Au-delà, un reste entre deux échos est une vraie phrase.
    private static let longestMisheard = 3

    public static func withoutEcho(_ segments: [TranscriptSegment]) -> [TranscriptSegment] {
        var others = segments.filter { $0.source == .system }.map(OtherSegment.init)
        guard !others.isEmpty else { return segments }
        // D'abord tous les échos possibles ; puis seulement ceux des moments où le micro entend bien les autres.
        let cleaned = segments.map { segment in
            segment.source == .microphone ? clean(segment, others: &others) : Cleaned(segment: segment)
        }
        return zip(segments, cleaned).compactMap { segment, cleaned in
            cleaned.repeated == 0 || isEchoing(around: segment, repeating: cleaned.repeated, others) ? cleaned.segment : segment
        }
    }

    /// `repeated` : les mots des autres que ce passage reprend ; ils ne comptent pas comme preuve contre lui.
    private static func isEchoing(around segment: TranscriptSegment, repeating repeated: Int, _ others: [OtherSegment]) -> Bool {
        let near = others.filter { $0.isNear(segment, within: aroundMs) }
        for moment in [near, others] {
            let spoken = moment.reduce(0) { $0 + $1.words.count } - repeated
            let echoed = moment.reduce(0) { $0 + $1.taken.count } - repeated
            if spoken >= enoughWords { return Double(echoed) >= Double(spoken) * echoShare }
        }
        return false
    }

    private struct Cleaned {
        /// Le passage sans ses échos, nil s'il n'en reste rien.
        var segment: TranscriptSegment?
        /// Combien de mots des autres y ont été reconnus.
        var repeated = 0
    }

    /// Les mots des autres reconnus sont marqués comme pris.
    private static func clean(_ segment: TranscriptSegment, others: inout [OtherSegment]) -> Cleaned {
        let words = Word.split(segment.text)
        let mine = timed(words, of: segment.startMs...max(segment.startMs, segment.endMs))
        var heard: [TimedWord] = []
        var places: [(segment: Int, word: Int)] = []
        for (index, other) in others.enumerated() where other.isNear(segment, within: toleranceMs) {
            for (word, timed) in timed(other.words, of: other.range).enumerated() where !other.taken.contains(word) {
                heard.append(timed)
                places.append((index, word))
            }
        }
        let runs = commonRuns(mine, heard, mine.indices, heard.indices)
        let common = runs.reduce(0) { $0 + $1.length }
        guard !runs.isEmpty, runs.contains(where: { $0.length >= certainRun }) || 2 * common >= mine.count else {
            return Cleaned(segment: segment)
        }

        var kept = Array(repeating: true, count: mine.count)
        for run in runs {
            for offset in 0..<run.length {
                kept[run.mine + offset] = false
                let place = places[run.heard + offset]
                others[place.segment].taken.insert(place.word)
            }
        }
        for rest in misheard(mine.map(\.key), heard.map(\.key), around: runs) {
            for index in rest { kept[index] = false }
        }
        let text = zip(words, kept).filter(\.1).map(\.0.text).joined(separator: " ")
        guard text.contains(where: { $0.isLetter || $0.isNumber }) else {
            return Cleaned(segment: nil, repeated: common)
        }
        var cleaned = segment
        cleaned.text = text
        return Cleaned(segment: cleaned, repeated: common)
    }

    private struct TimedWord {
        let key: String
        let atMs: Double
        let slackMs: Double

        func isEcho(of other: TimedWord) -> Bool {
            key == other.key && abs(atMs - other.atMs) <= Double(toleranceMs) + slackMs + other.slackMs
        }
    }

    /// Les mots d'un passage, répartis régulièrement entre son début et sa fin.
    private static func timed(_ words: [Word], of range: ClosedRange<Int>) -> [TimedWord] {
        let length = Double(range.upperBound - range.lowerBound)
        return words.enumerated().map { index, word in
            TimedWord(key: word.key, atMs: Double(range.lowerBound) + length * Double(index) / Double(words.count),
                      slackMs: length * toleranceShare)
        }
    }

    private struct Run {
        var mine: Int
        var heard: Int
        var length: Int

        /// Un écho certain se suit mot à mot jusqu'au bout, même là où l'heure déduite des mots a glissé.
        mutating func extend(_ mine: [TimedWord], _ heard: [TimedWord], _ mineRange: Range<Int>, _ heardRange: Range<Int>) {
            while self.mine > mineRange.lowerBound, self.heard > heardRange.lowerBound,
                  mine[self.mine - 1].key == heard[self.heard - 1].key {
                self.mine -= 1
                self.heard -= 1
                length += 1
            }
            while self.mine + length < mineRange.upperBound, self.heard + length < heardRange.upperBound,
                  mine[self.mine + length].key == heard[self.heard + length].key {
                length += 1
            }
        }
    }

    /// Les suites de mots communes, la plus longue d'abord, puis de chaque côté, dans le même ordre des deux côtés.
    private static func commonRuns(_ mine: [TimedWord], _ heard: [TimedWord], _ mineRange: Range<Int>, _ heardRange: Range<Int>) -> [Run] {
        guard var longest = longestRun(mine, heard, mineRange, heardRange), longest.length >= shortestRun else { return [] }
        if longest.length >= certainRun { longest.extend(mine, heard, mineRange, heardRange) }
        return commonRuns(mine, heard, mineRange.lowerBound..<longest.mine, heardRange.lowerBound..<longest.heard)
            + [longest]
            + commonRuns(mine, heard, (longest.mine + longest.length)..<mineRange.upperBound,
                         (longest.heard + longest.length)..<heardRange.upperBound)
    }

    /// La première des plus longues : l'écho vient avant celui qui répète.
    private static func longestRun(_ mine: [TimedWord], _ heard: [TimedWord], _ mineRange: Range<Int>, _ heardRange: Range<Int>) -> Run? {
        var best: Run?
        var previous = Array(repeating: 0, count: heardRange.count + 1)
        for i in mineRange {
            var current = previous
            current[0] = 0
            for (column, j) in heardRange.enumerated() {
                let length = mine[i].isEcho(of: heard[j]) ? previous[column] + 1 : 0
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

    private struct OtherSegment {
        let range: ClosedRange<Int>
        let words: [Word]
        /// Les mots déjà reconnus dans le micro.
        var taken: Set<Int> = []

        init(_ segment: TranscriptSegment) {
            range = segment.startMs...max(segment.startMs, segment.endMs)
            words = Word.split(segment.text)
        }

        func isNear(_ segment: TranscriptSegment, within ms: Int) -> Bool {
            range.lowerBound <= segment.endMs + ms && range.upperBound >= segment.startMs - ms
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
