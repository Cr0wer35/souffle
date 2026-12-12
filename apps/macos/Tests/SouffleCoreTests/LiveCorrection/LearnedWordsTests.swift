import Foundation
import Testing
import SouffleCore

/// Les mots appris restent sur ce Mac, bornés, et partent avec l'historique.
@Suite("LearnedWords")
struct LearnedWordsTests {
    /// Des réglages jetables : jamais ceux de l'utilisateur.
    private static func scratch() -> (UserDefaults, String) {
        let suite = "souffle-learned-\(UUID())"
        return (UserDefaults(suiteName: suite)!, suite)
    }

    @Test("Ignored counts read back as they were saved")
    func memoryRoundTrip() {
        let (defaults, suite) = Self.scratch()
        defer { defaults.removePersistentDomain(forName: suite) }
        let words = LearnedWords(defaults: defaults)
        var memory = words.memory
        memory.ignored([CorrectionSpan(range: 0..<5, from: "envoi", to: "envoie", category: nil)])
        memory.ignored([CorrectionSpan(range: 0..<5, from: "envoi", to: "envoie", category: nil)])
        words.save(memory)
        #expect(LearnedWords(defaults: defaults).memory.isSilenced("envoi"))
    }

    @Test("Words to leave as they are: no duplicate (whatever the case), 200 at most, the oldest leave first")
    func keptLimit() {
        let (defaults, suite) = Self.scratch()
        defer { defaults.removePersistentDomain(forName: suite) }
        let words = LearnedWords(defaults: defaults)
        for index in 0..<201 { words.keep("mot\(index)") }
        words.keep("MOT5")
        #expect(words.kept.count == LearnedWords.limit)
        #expect(words.kept.first == "mot1")
        #expect(!words.kept.contains("mot0"))
        #expect(words.kept.last == "MOT5")
        #expect(!words.kept.contains("mot5"))
        words.unkeep("mot100")
        #expect(!words.kept.contains("mot100"))
    }

    @Test("Blank words are not kept")
    func blank() {
        let (defaults, suite) = Self.scratch()
        defer { defaults.removePersistentDomain(forName: suite) }
        let words = LearnedWords(defaults: defaults)
        words.keep("  ")
        #expect(words.kept.isEmpty)
    }

    @Test("Clearing, as erasing the history or its texts does, leaves nothing of either list")
    func clear() {
        let (defaults, suite) = Self.scratch()
        defer { defaults.removePersistentDomain(forName: suite) }
        let words = LearnedWords(defaults: defaults)
        var memory = words.memory
        memory.ignored([CorrectionSpan(range: 0..<5, from: "envoi", to: "envoie", category: nil)])
        words.save(memory)
        words.keep("Kubernets")
        #expect(!words.isEmpty)
        words.clear()
        #expect(words.isEmpty)
        #expect(words.memory.entries.isEmpty && words.kept.isEmpty)
        #expect(defaults.dictionaryRepresentation().keys.allSatisfy { !$0.hasPrefix("liveCorrection") })
    }
}
