import SouffleCore
import Testing

@Suite("AppStyle")
struct AppStyleTests {
    @Test("Known apps get their style, variants included", arguments: [
        ("com.apple.Terminal", AppStyle.technical),
        ("com.stablyai.orca", .technical),
        ("com.microsoft.VSCodeInsiders", .technical),
        ("com.tinyspeck.slackmacgap", .message),
        ("net.whatsapp.WhatsApp", .message),
        ("com.apple.mail", .mail),
        ("com.apple.Notes", .document),
        ("notion.id", .document),
    ])
    func known(bundleID: String, style: AppStyle) {
        #expect(AppStyle.forApp(bundleID: bundleID) == style)
    }

    @Test("Browsers and unknown apps stay neutral")
    func neutral() {
        #expect(AppStyle.forApp(bundleID: "com.google.Chrome") == .neutral)
        #expect(AppStyle.forApp(bundleID: nil) == .neutral)
    }
}

@Suite("SpokenCommands")
struct SpokenCommandsTests {
    @Test("A new line after a sentence keeps its full stop")
    func afterSentence() {
        #expect(SpokenCommands.apply("Bonjour. Nouvelle ligne. Ça va ?") == "Bonjour.\nÇa va ?")
    }

    @Test("Commas around the command are dropped and the next line is capitalised")
    func betweenCommas() {
        #expect(SpokenCommands.apply("Bonjour, nouvelle ligne, comment ça va") == "Bonjour\nComment ça va")
    }

    @Test("New paragraph, French and English")
    func paragraph() {
        #expect(SpokenCommands.apply("Merci. Nouveau paragraphe. À demain.") == "Merci.\n\nÀ demain.")
        #expect(SpokenCommands.apply("Thanks. New paragraph. See you.") == "Thanks.\n\nSee you.")
    }

    @Test("The same words inside a sentence stay text")
    func notACommand() {
        let sentence = "On ouvre une nouvelle ligne de métro et je reviens à la ligne d'arrivée."
        #expect(SpokenCommands.apply(sentence) == sentence)
    }

    @Test("A command at the very end leaves a trailing line break")
    func atEnd() {
        #expect(SpokenCommands.apply("Liste des courses, à la ligne") == "Liste des courses\n")
    }

    @Test("The first line keeps its case")
    func firstLine() {
        #expect(SpokenCommands.apply("et puis voilà") == "et puis voilà")
    }
}

@Suite("PersonalDictionary")
struct PersonalDictionaryTests {
    @Test("a new word goes first, and one written differently replaces the old one")
    func addingWords() {
        #expect(PersonalDictionary.adding("Kubernetes, souffle", to: ["Souffle", "Maison Verdier"]) == ["Kubernetes", "souffle", "Maison Verdier"])
        #expect(PersonalDictionary.adding(" , ", to: ["Souffle"]) == ["Souffle"])
    }

    @Test("Commas and lines separate words, duplicates ignored case-insensitively")
    func parse() {
        #expect(PersonalDictionary.parse(" Souffle, Maison Verdier\nsouffle,, Claire ") == ["Souffle", "Maison Verdier", "Claire"])
    }

    @Test("Keyterms respect ElevenLabs limits")
    func keyterms() {
        let words = ["Souffle", String(repeating: "a", count: 21)] + (0..<60).map { "mot\($0)" }
        let terms = PersonalDictionary.keyterms(from: words)
        #expect(terms.count == PersonalDictionary.maxKeyterms)
        #expect(terms.first == "Souffle")
        #expect(terms.allSatisfy { $0.count <= PersonalDictionary.maxKeytermLength })
    }
}

@Suite("SpokenCommands, chained and edges")
struct SpokenCommandsChainTests {
    @Test("Chained commands all apply", arguments: [
        ("Merci. Nouveau paragraphe. Nouvelle ligne. Ok", "Merci.\n\n\nOk"),
        ("Bonjour. Nouvelle ligne. Nouveau paragraphe. Salut", "Bonjour.\n\n\nSalut"),
        ("A. Nouvelle ligne. Nouvelle ligne. B", "A.\n\nB"),
    ])
    func chained(input: String, expected: String) {
        #expect(SpokenCommands.apply(input) == expected)
    }

    @Test("A technical sentence with « newline » as a word stays text")
    func newlineWord() {
        #expect(SpokenCommands.apply("Split on comma, newline and tab.") == "Split on comma, newline and tab.")
    }

    @Test("Edge line breaks dictated by the user survive Claude's trimming")
    func edgeBreaks() {
        #expect(SpokenCommands.restoringEdgeBreaks(of: "Liste\n", in: "Liste des courses.") == "Liste des courses.\n")
        #expect(SpokenCommands.restoringEdgeBreaks(of: "\nBonjour", in: "Bonjour.\n") == "\nBonjour.")
    }
}

@Suite("Typography with line breaks")
struct TypographyLineBreakTests {
    @Test("No space before a text that starts with a line break")
    func noSpaceBeforeBreak() {
        #expect(Typography.fit("\nBonjour", after: "Salut.") == "\nBonjour")
    }
}

@Suite("AppStyle selection fallback")
struct SelectionFallbackTests {
    @Test("Code editors are excluded from the copy fallback, terminals are not")
    func editors() {
        #expect(AppStyle.copiesLineWithoutSelection(bundleID: "com.microsoft.VSCode"))
        #expect(!AppStyle.copiesLineWithoutSelection(bundleID: "com.apple.Terminal"))
    }
}
