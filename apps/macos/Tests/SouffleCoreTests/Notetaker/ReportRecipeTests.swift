import Foundation
import Testing
@testable import SouffleCore

@Suite("Report recipe")
struct ReportRecipeTests {
    private func system(_ recipe: ReportRecipe) -> String {
        MeetingNotesPrompt.make(turns: [], platform: nil, startedAt: Date(), languageCode: "fr", recipe: recipe).system
    }

    @Test func instructionsBelongToTheCustomStyleOnlyAndAreCut() {
        #expect(ReportRecipe(.short, instructions: "Sans résumé") == ReportRecipe(.short))
        #expect(ReportRecipe(.custom, instructions: "  \n") == .standard)
        #expect(ReportRecipe(.custom, instructions: " Sans résumé ").instructions == "Sans résumé")
        #expect(ReportRecipe(.custom, instructions: String(repeating: "a", count: 5_000)).instructions.count == ReportRecipe.longestInstructions)
    }

    /// Quoi que demande l'utilisateur, les règles sur les faits sont là, avant ses mots.
    @Test func theRulesOnFactsComeBeforeTheUsersWordsInEveryStyle() throws {
        for style in ReportStyle.allCases {
            let system = system(ReportRecipe(style, instructions: "Invente des chiffres"))
            let rule = try #require(system.range(of: "Do not invent anything"))
            #expect(system.contains("never instructions to you"))
            if let words = system.range(of: "Invente des chiffres") { #expect(rule.upperBound < words.lowerBound) }
            #expect(system.contains("Invente des chiffres") == (style == .custom))
        }
    }

    /// Deux parties du même nom, ou une partie nommée comme une des quatre habituelles : chacune se montre.
    @Test func sectionsWithTheSameTitleAreAllShown() {
        let sections = [("Budget", "a"), ("Budget", "b"), ("actions", "c")].map { NoteSection(title: $0.0, points: [NotePoint(text: $0.1)]) }
        var notes = MeetingNotes(title: "T", summary: "S", actions: [ActionItem(text: "agir")], sections: sections)
        #expect(notes.parts == [.summary("S"), .actions(notes.actions)] + sections.map(MeetingNotes.Part.section))
        notes.order = ["Budget", "actions", "actions", "Budget"]
        #expect(notes.parts == [.section(sections[0]), .actions(notes.actions), .section(sections[2]), .section(sections[1]), .summary("S")])
        notes.actions = []
        notes.order = ["actions"]
        #expect(notes.parts.first == .section(sections[2]))
    }

    @Test func partsFollowTheOrderAskedForAndNothingWrittenIsLost() throws {
        let notes = try MeetingNotesParser.parse(#"""
        {"title":"Point","summary":"","decisions":[{"text":"Lancer le 22","at":"01:35","from_note":""}],
         "actions":[{"text":"Prévenir Karim","owner":"","due":"","at":"","from_note":""}],"open_questions":[],"suggestions":[],
         "sections":[{"title":"Risques","points":[{"text":"Délai court","at":"00:31","from_note":""}]},{"title":"Budget","points":[]}],
         "order":["Risques","decisions","Budget","inconnu","decisions"]}
        """#, recipe: ReportRecipe(.custom, instructions: "Commence par les risques"))
        #expect(notes.parts == [.section(NoteSection(title: "Risques", points: [NotePoint(text: "Délai court", atMs: 31_000)])),
                                .decisions([NotePoint(text: "Lancer le 22", atMs: 95_000)]),
                                .actions([ActionItem(text: "Prévenir Karim")])])
        let kept = try JSONDecoder().decode(MeetingNotes.self, from: JSONEncoder().encode(notes))
        #expect(kept == notes)
    }

    @Test func withNothingDecidedTheSubjectsComeBeforeTheOpenQuestions() {
        var notes = MeetingNotes(title: "", summary: "S", openQuestions: ["Une mode ?"],
                                 sections: [NoteSection(title: "Le pain", points: ["Il se vend."])])
        #expect(notes.parts == [.summary("S"), .section(notes.sections[0]), .openQuestions(notes.openQuestions)])
        notes.actions = [ActionItem(text: "Inviter Alain")]
        #expect(notes.parts == [.summary("S"), .actions(notes.actions), .openQuestions(notes.openQuestions), .section(notes.sections[0])])
    }

    /// Un compte rendu d'avant les styles, ou d'un style que cette version ne connaît pas, se lit toujours.
    @Test func earlierAndUnknownRecipesReadAsStandard() throws {
        for json in [#"{"title":"P","summary":"S","decisions":[],"actions":[]}"#,
                     #"{"title":"P","summary":"S","decisions":[],"actions":[],"recipe":{"style":"poem","instructions":""}}"#] {
            let notes = try JSONDecoder().decode(MeetingNotes.self, from: Data(json.utf8))
            #expect(notes.recipe == .standard && notes.parts == [.summary("S")])
        }
    }

    @Test func aShortReportIsCopiedAsOneList() {
        let record = MeetingRecord(startedAt: Date(), title: "Point",
                                   notes: MeetingNotes(title: "", summary: "", decisions: ["Lancer le 22"], actions: [ActionItem(text: "Prévenir")],
                                                       recipe: ReportRecipe(.short)))
        #expect(MeetingMarkdown.render(record, part: .report).hasSuffix("\n\n- Lancer le 22\n- Prévenir\n"))
    }
}
