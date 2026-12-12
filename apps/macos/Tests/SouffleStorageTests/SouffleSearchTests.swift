import Foundation
import Testing
import SouffleCore
@testable import SouffleStorage

@Suite("SouffleSearch")
struct SouffleSearchTests {
    /// Un fichier avec ces dictées, et la recherche ouverte dessus.
    private func search(over dictations: [DictationRecord], meetings: [MeetingRecord] = [],
                        in database: TemporaryDatabase) async throws -> SouffleSearch {
        let store = try SQLiteDictationStore(fileURL: database.fileURL)
        for record in dictations { try await store.insert(record) }
        let meetingStore = try SQLiteMeetingStore(fileURL: database.fileURL)
        for record in meetings { try await meetingStore.save(record) }
        return try SouffleSearch(fileURL: database.fileURL)
    }

    private func dictationIDs(_ results: SearchResults) -> [UUID] {
        results.dictations.compactMap { if case .dictation(let id) = $0.target { id } else { nil } }
    }

    @Test func accentsAndCaseNeverMatter() async throws {
        let database = try TemporaryDatabase()
        let summer = Dictations.record(1, text: "On part en vacances l’été prochain")
        let search = try await search(over: [summer, Dictations.record(2, text: "Rien à voir")], in: database)
        for query in ["ete", "été", "ÉTÉ", "Ete", "l'ete", "l’été prochain", "VACANCES"] {
            #expect(try await dictationIDs(search.search(query)) == [summer.id], "\(query)")
        }
    }

    @Test func wordsMatchByTheirBeginningOnly() async throws {
        let database = try TemporaryDatabase()
        let budget = Dictations.record(1, text: "Le budget de mars")
        let search = try await search(over: [budget], in: database)
        #expect(try await dictationIDs(search.search("budg")) == [budget.id])
        #expect(try await dictationIDs(search.search("le budg")) == [budget.id])
        #expect(try await search.search("dget").isEmpty)
    }

    /// Chaque mot doit être là, dans n'importe quel ordre : comme la recherche des réunions.
    @Test func everyWordInAnyOrder() async throws {
        let database = try TemporaryDatabase()
        let budget = Dictations.record(1, text: "Le budget de mars")
        let search = try await search(over: [budget, Dictations.record(2, text: "Le budget d’avril")], in: database)
        #expect(try await dictationIDs(search.search("mars budget")) == [budget.id])
        #expect(try await dictationIDs(search.search("mar bud")) == [budget.id])
        #expect(try await search.search("budget juin").isEmpty)
        #expect(try await dictationIDs(search.search("budget")).count == 2)
    }

    @Test func eachWordBecomesAQuotedPrefix() {
        #expect(FullTextQuery.match("Mars budg") == "\"mars\"* \"budg\"*")
        #expect(FullTextQuery.match("a\"b NOT (x) l’été*") == "\"a\"* \"b\"* \"not\"* \"x\"* \"l\"* \"ete\"*")
        #expect(FullTextQuery.match(" \"*- ") == nil)
    }

    @Test func quotesAndOperatorsAreOnlyText() async throws {
        let database = try TemporaryDatabase()
        let quoted = Dictations.record(1, text: "Il a dit « NOT budget » puis abc-defg")
        let search = try await search(over: [quoted, Dictations.record(2, text: "autre chose")], in: database)
        #expect(try await dictationIDs(search.search("\"budget\"")) == [quoted.id])
        #expect(try await dictationIDs(search.search("\"not budget")) == [quoted.id])
        #expect(try await dictationIDs(search.search("abc-defg")) == [quoted.id])
        for query in ["\"", "*", "-", "!!!", "(", "^", "« »", "\"\"\"", ":"] {
            #expect(try await search.search(query).isEmpty, "\(query)")
        }
        for query in ["NOT", "a OR b", "budget AND", "titre:x", "^a", "budget*", "x NEAR y", "(budget)"] {
            _ = try await search.search(query)
        }
        #expect(try await dictationIDs(search.search("(budget)")) == [quoted.id])
    }

    @Test(arguments: ["", "   ", "\n\t"])
    func emptyInputFindsNothing(query: String) async throws {
        let database = try TemporaryDatabase()
        let search = try await search(over: [Dictations.record(1, text: "texte")], in: database)
        #expect(try await search.search(query).isEmpty)
    }

    @Test func mostRelevantFirstWithinAGroup() async throws {
        let database = try TemporaryDatabase()
        let once = Dictations.record(1, text: "Une longue dictée qui parle de bien des choses et cite le budget une seule fois en passant")
        let often = Dictations.record(2, text: "Budget, budget, budget")
        let twice = Dictations.record(3, text: "Le budget et encore le budget du trimestre")
        let search = try await search(over: [once, often, twice, Dictations.record(4, text: "sans rapport")], in: database)
        #expect(try await dictationIDs(search.search("budget")) == [often.id, twice.id, once.id])
        #expect(try await dictationIDs(search.search("budget", limit: 2)) == [often.id, twice.id])
    }

    @Test func excerptsHighlightTheWordsAsWritten() async throws {
        let database = try TemporaryDatabase()
        let long = Dictations.record(1, text: (1...40).map { "mot\($0)" }.joined(separator: " ") + " l’été arrive enfin, " +
                                     (41...80).map { "mot\($0)" }.joined(separator: " "))
        let search = try await search(over: [long], in: database)
        let excerpt = try #require(try await search.search("ete arr").dictations.first?.excerpt)
        // Chaque mot trouvé est surligné à part, tel qu’écrit.
        #expect(excerpt.parts.filter(\.isHighlighted).map(\.text) == ["été", "arrive"])
        #expect(excerpt.text.hasPrefix("…"))
        #expect(excerpt.text.hasSuffix("…"))
        #expect(excerpt.text.contains("l’été arrive enfin"))
        #expect(!excerpt.text.contains("\u{2}") && !excerpt.text.contains("\u{3}"))
        #expect(excerpt.text.split(separator: " ").count <= 14)
    }

    @Test func excerptMarkersBecomeParts() {
        #expect(SouffleSearch.excerpt("…le \u{2}budget\u{3} \u{2}de\u{3} mars").parts == [
            SearchExcerpt.Part("…le "), SearchExcerpt.Part("budget", isHighlighted: true), SearchExcerpt.Part(" "),
            SearchExcerpt.Part("de", isHighlighted: true), SearchExcerpt.Part(" mars"),
        ])
        #expect(SouffleSearch.excerpt("").parts.isEmpty)
    }

    @Test func meetingsAndNotesAreGroupedWithWhereToOpenThem() async throws {
        let database = try TemporaryDatabase()
        var meeting = Meetings.record("Budget annuel", notes: MeetingNotes(title: "Arbitrages", summary: "Le budget tient",
                                                                           decisions: ["Budget validé"],
                                                                           actions: [ActionItem(text: "Envoyer le budget")]))
        meeting.segments = [TranscriptSegment(source: .system, startMs: 0, endMs: 900, text: "Bonjour"),
                            TranscriptSegment(source: .system, startMs: 4_500, endMs: 6_000, text: "Le budget est serré")]
        let dictation = Dictations.record(1, text: "Relire le budget")
        let search = try await search(over: [dictation], meetings: [meeting], in: database)

        let results = try await search.search("budget")
        #expect(results.dictations.map(\.target) == [.dictation(dictation.id)])
        #expect(results.meetings.map(\.target) == [.meetingText(meetingID: meeting.id, kind: .title),
                                                   .meetingPassage(meetingID: meeting.id, startMs: 4_500)])
        #expect(Set(results.notes.map(\.target)) == [.meetingText(meetingID: meeting.id, kind: .summary),
                                                     .meetingText(meetingID: meeting.id, kind: .decision),
                                                     .meetingText(meetingID: meeting.id, kind: .action)])
        #expect(results.meetings.last?.excerpt.parts.filter(\.isHighlighted).map(\.text) == ["budget"])
        #expect(try await search.search("arbitrages").notes.map(\.target) == [.meetingText(meetingID: meeting.id, kind: .notesTitle)])
    }

    @Test func erasedAndDeletedContentIsNeverFound() async throws {
        let database = try TemporaryDatabase()
        let meeting = Meetings.record("Projet secret", text: "le code secret")
        let search = try await search(over: [Dictations.record(1, text: "mon secret"), Dictations.record(2)],
                                      meetings: [meeting], in: database)
        #expect(try await search.search("secret").dictations.count == 1)
        try await SQLiteDictationStore(fileURL: database.fileURL).eraseTexts()
        try await SQLiteMeetingStore(fileURL: database.fileURL).delete(meeting.id)
        #expect(try await search.search("secret").isEmpty)
        // La connexion de la recherche est restée ouverte pendant l'effacement : rien ne reste lisible pour autant.
        #expect(try database.contains("secret") == false)
    }
}
