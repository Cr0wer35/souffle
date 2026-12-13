import Testing
@testable import SouffleCore

@Suite("CorrectionFilter")
struct CorrectionFilterTests {
    static let typed = "Je lui envoi le dossier Kubernets demain a midi."
    static let fixed = "Je lui envoie le dossier Kubernetes demain à midi."
    static let block = TextBlock(text: typed, utf16Range: 100..<(100 + typed.utf16.count))
    static let reply = CorrectionReply(shouldCorrect: true, corrected: fixed)

    @Test("Nothing to drop: the reply is unchanged")
    func untouched() {
        #expect(CorrectionFilter.apply(Self.reply, to: Self.block, dictionary: [], memory: CorrectionMemory()) == Self.reply)
    }

    @Test("A dictionary word, as written there, is never touched; the other changes stay")
    func dictionary() {
        let filtered = CorrectionFilter.apply(Self.reply, to: Self.block, dictionary: ["Kubernets"], memory: CorrectionMemory())
        #expect(filtered.corrected == "Je lui envoie le dossier Kubernets demain à midi.")
        #expect(filtered.shouldCorrect)
    }

    @Test("A word ignored twice is no longer proposed; once is not enough")
    func ignoredTwice() {
        var memory = CorrectionMemory()
        let envoi = CorrectionSpan(range: 107..<112, from: "envoi", to: "envoie", category: nil)
        memory.ignored([envoi])
        #expect(CorrectionFilter.apply(Self.reply, to: Self.block, dictionary: [], memory: memory) == Self.reply)
        memory.ignored([envoi])
        let filtered = CorrectionFilter.apply(Self.reply, to: Self.block, dictionary: [], memory: memory)
        #expect(filtered.corrected == "Je lui envoi le dossier Kubernetes demain à midi.")
    }

    @Test("A moved dictionary word: both halves of the move go, or the word would be lost or doubled")
    func movedWord() {
        let typed = "je sais pas où est Kubernetes dans le dossier"
        let reply = CorrectionReply(shouldCorrect: true, corrected: "je sais pas où Kubernetes est dans le dossier")
        let filtered = CorrectionFilter.apply(reply, to: TextBlock(text: typed, utf16Range: 0..<typed.utf16.count),
                                              dictionary: ["Kubernetes", "est"], memory: CorrectionMemory())
        #expect(!filtered.shouldCorrect)
    }

    @Test("Everything dropped: nothing to correct")
    func allDropped() {
        let filtered = CorrectionFilter.apply(Self.reply, to: Self.block, dictionary: ["envoi", "Kubernets", "a"],
                                              memory: CorrectionMemory())
        #expect(!filtered.shouldCorrect)
    }

    @Test("A rewrite stays a rewrite: filtering never brings it under the machine's limit")
    func rewrite() {
        let typed = "Bon ben le truc marche pas trop là Kubernets"
        let block = TextBlock(text: typed, utf16Range: 0..<typed.utf16.count)
        let rewrite = CorrectionReply(shouldCorrect: true, corrected: "Eh bien cette chose fonctionne mal ici Kubernetes")
        #expect(CorrectionFilter.apply(rewrite, to: block, dictionary: ["Kubernets"], memory: CorrectionMemory()) == rewrite)
    }

    @Test("A reply that corrects nothing is left as it is")
    func clean() {
        let clean = CorrectionReply(shouldCorrect: false, corrected: "")
        #expect(CorrectionFilter.apply(clean, to: Self.block, dictionary: ["envoi"], memory: CorrectionMemory()) == clean)
    }
}

@Suite("CorrectionMemory")
struct CorrectionMemoryTests {
    @Test("Counted per typed word, whatever its case; accepting it resets the count")
    func counts() {
        var memory = CorrectionMemory()
        memory.ignored([CorrectionSpan(range: 0..<5, from: "Envoi", to: "Envoie", category: nil)])
        memory.ignored([CorrectionSpan(range: 9..<14, from: "envoi", to: "envoie", category: nil)])
        #expect(memory.isSilenced("ENVOI"))
        memory.accepted([CorrectionSpan(range: 0..<5, from: "envoi", to: "envoie", category: nil)])
        #expect(!memory.isSilenced("envoi"))
        #expect(memory.entries.isEmpty)
    }

    @Test("A word repeated in one suggestion counts once")
    func oncePerSuggestion() {
        var memory = CorrectionMemory()
        let span = CorrectionSpan(range: 0..<1, from: "a", to: "à", category: nil)
        memory.ignored([span, span])
        #expect(!memory.isSilenced("a"))
    }

    @Test("200 words at most: the oldest leave first; ignoring a word again makes it the newest")
    func limit() {
        var memory = CorrectionMemory()
        func ignore(_ word: String) {
            memory.ignored([CorrectionSpan(range: 0..<1, from: word, to: word + "e", category: nil)])
        }
        for index in 0..<200 { ignore("mot\(index)") }
        ignore("mot0")
        ignore("nouveau")
        #expect(memory.entries.count == CorrectionMemory.limit)
        #expect(memory.entries.first?.word == "mot2")
        #expect(memory.entries.contains { $0.word == "mot0" && $0.count == 2 })
        #expect(!memory.entries.contains { $0.word == "mot1" })
        #expect(memory.entries.last?.word == "nouveau")
    }
}
