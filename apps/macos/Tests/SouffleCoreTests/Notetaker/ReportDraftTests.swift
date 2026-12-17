import Foundation
import Testing
@testable import SouffleCore

/// Le compte rendu se montre pendant que Claude l'écrit : chaque début de réponse doit se lire, sans rien d'inventé.
@Suite("Report being written")
struct ReportDraftTests {
    private let answer = #"""
        {"title":"Refonte","summary":"Le « site » dit \"oui\" à l'été \u00e9 😀.","decisions":[{"text":"Garder la vidéo","at":"00:51","from_note":""},
         {"text":"Sans compte","at":"01:41","from_note":"Sans compte"}],"actions":[{"text":"Envoyer le devis","owner":"Moi","due":"ce soir","at":"","from_note":""}],
         "open_questions":[],"sections":[{"title":"Le panier","points":[{"text":"Un client sur trois abandonne, {hélas} [sic]","at":"","from_note":""}]}],"suggestions":["Et le prix ?"]}
        """#

    @Test func everyBeginningReadsAndOnlyGrows() throws {
        let whole = try MeetingNotesParser.parse(answer, userNotes: "sans compte")
        var longest = (summary: 0, decisions: 0, sections: 0)
        for end in answer.indices {
            guard let draft = MeetingNotesParser.draft(String(answer[..<end]), userNotes: "sans compte") else { continue }
            #expect(whole.summary.hasPrefix(draft.summary.trimmingCharacters(in: .whitespaces).dropLast(2)))
            #expect(draft.decisions.count >= longest.decisions && draft.sections.count >= longest.sections && draft.summary.count + 2 >= longest.summary)
            longest = (draft.summary.count, draft.decisions.count, draft.sections.count)
        }
        #expect(MeetingNotesParser.draft(answer, userNotes: "sans compte") == whole)
    }

    @Test func aHalfWrittenLineIsShownAsFarAsItGoes() throws {
        let draft = try #require(MeetingNotesParser.draft(#"{"title":"T","summary":"On décale.","decisions":[{"text":"Lancer le 22 jan"#))
        #expect(draft.decisions == ["Lancer le 22 jan"])
        // Une clé, un échappement ou une heure à moitié écrits ne font perdre que ce qu'ils commençaient.
        for tail in [#"","at":"01:3"#, #"","a"#, #"","at":"#, #"\"#, #"\u00"#] {
            let draft = try #require(MeetingNotesParser.draft(#"{"title":"T","summary":"On décale.","decisions":[{"text":"Lancer le 22"# + tail))
            #expect(draft.summary == "On décale.")
            #expect(draft.decisions.count <= 1)
        }
    }

    @Test func nothingToShowYet() {
        for start in ["", "{", #"{"tit"#, #"{"title":"Refon"#, #"{"title":"Refonte","summary":""#, "Voici"] {
            #expect(MeetingNotesParser.draft(start) == nil)
        }
    }
}
