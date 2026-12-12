import Testing
import SouffleCore

@Suite("StaticSearch")
struct StaticSearchTests {
    private let entries = [
        StaticSearchEntry(id: "key", title: "Clé ElevenLabs", keywords: ["API", "transcription"]),
        StaticSearchEntry(id: "hotkey", title: "Touche de dictée", keywords: ["fn", "raccourci"]),
        StaticSearchEntry(id: "history", title: "Historique"),
        StaticSearchEntry(id: "shortcut", title: "Raccourcis", keywords: ["snippets"]),
    ]

    private func ids(_ query: String) -> [String] {
        StaticSearch.matches(query, in: entries).map(\.id)
    }

    @Test func accentsAndCaseNeverMatter() {
        #expect(ids("cle") == ["key"])
        #expect(ids("CLÉ") == ["key"])
        #expect(ids("dictee") == ["hotkey"])
        #expect(ids("touche de dictée") == ["hotkey"])
    }

    @Test func eachWordMatchesTheBeginningOfAWordInAnyOrder() {
        #expect(ids("elev cle") == ["key"])
        #expect(ids("hist") == ["history"])
        #expect(ids("venlabs").isEmpty)
        #expect(ids("cle fn").isEmpty)
    }

    @Test func titleMatchesComeBeforeKeywordMatches() {
        #expect(ids("raccourci") == ["shortcut", "hotkey"])
        #expect(ids("api") == ["key"])
        #expect(ids("transcription elevenlabs") == ["key"])
    }

    @Test(arguments: ["", "  ", "\"", "*", "« »", "-"])
    func inputWithoutAnyWordFindsNothing(query: String) {
        #expect(ids(query).isEmpty)
    }
}
