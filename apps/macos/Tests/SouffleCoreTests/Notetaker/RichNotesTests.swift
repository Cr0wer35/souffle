import Foundation
import Testing
@testable import SouffleCore

@Suite("Notes with lists, bold and italic, kept in Markdown")
struct RichNotesTests {
    @Test func everyKindOfLineIsReadAndWrittenBack() {
        let markdown = """
            Point du lundi
            - devis **4 800 €**
              - payé en *deux* fois
            - [ ] appeler Claire
            - [x] envoyer ***l’export***
            1. maquettes
            2. tests
            """
        let notes = RichNotes(markdown: markdown)
        #expect(notes.text == "Point du lundi\n•\tdevis 4 800 €\n\t•\tpayé en deux fois\n☐\tappeler Claire\n☑\tenvoyer l’export\n№\tmaquettes\n№\ttests")
        let text = notes.text as NSString
        #expect(notes.bold.map { text.substring(with: NSRange($0)) } == ["4 800 €", "l’export"])
        #expect(notes.italic.map { text.substring(with: NSRange($0)) } == ["deux", "l’export"])
        #expect(notes.markdown == markdown)
    }

    /// Les notes d'avant l'éditeur, tapées à la main.
    @Test(arguments: ["devis 4800 ok -> claire\nexport mercredi ?", "3 * 4 * 5", "prix * quantité", "**", "a ** b", "", "\n\n", "  retrait",
                      "le 2026. Puis", "2. tests", "C:\\dossier", "#1", "-5 %", "snake_case_name"])
    func oldNotesReadAsTheyWereTyped(_ typed: String) {
        let notes = RichNotes(markdown: typed)
        #expect(notes.text == typed)
        #expect(notes.bold.isEmpty && notes.italic.isEmpty)
        #expect(RichNotes(markdown: notes.markdown) == notes)
    }

    /// Ce qui est dans l'éditeur revient à l'identique, même quand le texte ressemble à du Markdown.
    @Test(arguments: [
        RichNotes(text: "- pas une puce"), RichNotes(text: "1. pas une liste\n2. non plus"), RichNotes(text: "*étoiles* et \\ barre"),
        RichNotes(text: "un deux trois", bold: [0..<7], italic: [3..<13]),
        RichNotes(text: "un deux trois", bold: [0..<2], italic: [3..<7]),
        RichNotes(text: "abcd", bold: [0..<2], italic: [2..<4]),
        RichNotes(text: "•\t- tiret\n№\t\n☑\t*\n\t\t☐\t2 * 3 * 4", bold: [2..<3]),
        RichNotes(text: "👍🏽 ok 👍🏽", bold: [0..<4], italic: [8..<12]),
        RichNotes(text: "•\tgras\n•\tgras aussi", bold: [2..<6, 9..<19]),
        RichNotes(text: "•\t[ ] pas une case\n•\t[x] non plus\n•\t[lien]"), RichNotes(text: "C:\\.config \\d+ \\\\*"),
    ])
    func theEditorFindsItsTextBack(_ notes: RichNotes) {
        #expect(RichNotes(markdown: notes.markdown) == notes, "\(notes.markdown)")
    }

    @Test func spacesAtTheEdgesOfAStyleAreLeftOut() {
        #expect(RichNotes(text: "un deux trois", bold: [2..<8]).markdown == "un **deux** trois")
        #expect(RichNotes(text: "un  deux", bold: [2..<4]).markdown == "un  deux")
        // Un style d'une ligne à l'autre se ferme à la fin de chacune.
        #expect(RichNotes(text: "un\n•\tdeux", bold: [0..<9]).markdown == "**un**\n- **deux**")
    }

    @Test func numbersFollowTheListAndItsLevels() {
        let notes = RichNotes(text: "№\ta\n\t№\tb\n\t№\tc\n№\td\n•\te\n№\tf")
        #expect(notes.markdown == "1. a\n  1. b\n  2. c\n2. d\n- e\n1. f")
        #expect(RichNotes(markdown: notes.markdown) == notes)
    }

    @Test func pastedInTheMiddleOfALineTheFirstPieceIsNotANewLine() {
        #expect(RichNotes(markdown: "- un\n- **deux**", startsInLine: true) == RichNotes(text: "- un\n•\tdeux", bold: [7..<11]))
    }

    /// Un fichier de Windows, un vieux Mac, une page web : une seule sorte de fin de ligne entre dans l'éditeur.
    @Test(arguments: ["\r\n", "\r", "\u{2028}", "\u{2029}", "\u{85}", "\n"])
    func everyLineEndingBecomesTheSame(_ ending: String) {
        #expect(RichNotes(markdown: "- un\(ending)- deux\(ending)", from: .elsewhere).text == "•\tun\n•\tdeux\n")
    }

    @Test(arguments: ["C:\\.config", "\\d+\\.\\d*", "2*3*4", "a*b*c", "\\*"])
    func textFromElsewhereKeepsItsBackslashesAndStars(_ pasted: String) {
        let notes = RichNotes(markdown: pasted, from: .elsewhere)
        #expect(notes == RichNotes(text: pasted))
        #expect(RichNotes(markdown: notes.markdown) == notes)
        #expect(notes.sharedText == pasted)
    }

    @Test func stylesFromElsewhereAreRead() {
        #expect(RichNotes(markdown: "- **devis** et *(délai)*", from: .elsewhere)
            == RichNotes(text: "•\tdevis et (délai)", bold: [2..<7], italic: [11..<18]))
    }

    @Test func theSearchSeesNoMarks() {
        #expect(RichNotes.plainText("- **devis** signé\n  - [x] *payé*\n1. test") == "• devis signé\n☑ payé\n1. test")
    }
}

@Suite("Keys and buttons in the notes")
struct NoteEditingTests {
    /// Le texte avec « | » au curseur, ou deux « | » autour de la sélection.
    private func after(_ marked: String, _ act: (NoteEditing, NSRange) -> NoteChange?) -> String? {
        let parts = marked.components(separatedBy: "|")
        let start = parts[0].utf16.count
        let selection = NSRange(location: start, length: parts.count > 2 ? parts[1].utf16.count : 0)
        let text = NSMutableString(string: parts.joined())
        guard let change = act(NoteEditing(text as String), selection) else { return nil }
        for edit in change.edits.reversed() { text.replaceCharacters(in: edit.range, with: edit.replacement) }
        if change.selection.length > 0 { text.insert("|", at: change.selection.upperBound) }
        text.insert("|", at: change.selection.location)
        return text as String
    }

    @Test func returnOpensTheNextLineOfTheList() {
        let act = { (editing: NoteEditing, selection: NSRange) in editing.newline(selection) }
        #expect(after("•\tun|", act) == "•\tun\n•\t|")
        #expect(after("☑\tfait|", act) == "☑\tfait\n☐\t|")
        #expect(after("\t№\tun |deux", act) == "\t№\tun \n\t№\t|deux")
        #expect(after("•\tun |deux| trois", act) == "•\tun \n•\t| trois")
        // Une ligne vide remonte, puis quitte la liste.
        #expect(after("•\tun\n\t•\t|", act) == "•\tun\n•\t|")
        #expect(after("•\tun\n•\t|", act) == "•\tun\n|")
        #expect(after("du texte|", act) == nil)
    }

    @Test func backspaceAtTheStartOfALineTakesItsMarkAway() {
        let act = { (editing: NoteEditing, selection: NSRange) in editing.backspace(selection) }
        #expect(after("•\t|un", act) == "|un")
        #expect(after("\t☐\t|un", act) == "☐\t|un")
        #expect(after("•\tu|n", act) == nil)
        #expect(after("|un", act) == nil)
    }

    @Test func deletingForwardJoinsTheNextLineWithoutItsMark() {
        let act = { (editing: NoteEditing, selection: NSRange) in editing.deleteForward(selection) }
        #expect(after("•\tun|\n\t☐\tdeux", act) == "•\tun|deux")
        #expect(after("un|\ndeux", act) == nil)
        #expect(after("un|", act) == nil)
    }

    @Test func aTypedMarkBecomesAListAtTheSpace() {
        let act = { (editing: NoteEditing, selection: NSRange) in editing.space(selection) }
        #expect(after("-|", act) == "•\t|")
        #expect(after("un\n[]|deux", act) == "un\n☐\t|deux")
        #expect(after("1.|", act) == "№\t|")
        // Une case tapée dans une puce la remplace.
        #expect(after("\t•\t[]|", act) == "\t☐\t|")
        #expect(after("prix -|", act) == nil)
        #expect(after("•\t-|", act) == nil)
        #expect(after("2026.|", act) == nil)
    }

    @Test func tabMovesTheChosenLinesOfTheList() {
        #expect(after("•\tu|n\n•\tde|ux\ntexte") { $0.indent(by: 1, $1) } == "\t•\tu|n\n\t•\tde|ux\ntexte")
        #expect(after("\t•\tun|") { $0.indent(by: -1, $1) } == "•\tun|")
        #expect(after("•\tun|") { $0.indent(by: -1, $1) } == nil)
        #expect(after("\t\t\t\t•\tun|") { $0.indent(by: 1, $1) } == nil)
        #expect(after("texte|") { $0.indent(by: 1, $1) } == nil)
    }

    @Test func aButtonTurnsTheChosenLinesIntoAListAndBack() {
        #expect(after("u|n\n\nde|ux") { $0.toggle(.task(done: false), $1) } == "☐\tu|n\n\n☐\tde|ux")
        #expect(after("|") { $0.toggle(.bullet, $1) } == "•\t|")
        #expect(after("•\tu|n\n☐\tdeux| ") { $0.toggle(.bullet, $1) } == "•\tu|n\n•\tdeux| ")
        #expect(after("☑\tu|n\n☐\tdeux| ") { $0.toggle(.task(done: false), $1) } == "u|n\ndeux| ")
    }

    /// Un « \r » resté dans le texte ne fait jamais tourner en rond.
    @Test(arguments: ["un\r\ndeux\r\n", "un\rdeux\r", "un\r\n", "\r\n\r\n", "\u{2029}un"])
    func anyLineEndingIsSteppedOver(_ text: String) {
        let editing = NoteEditing(text)
        let all = NSRange(location: 0, length: text.utf16.count)
        _ = editing.toggle(.bullet, all)
        _ = editing.indent(by: 1, all)
        for location in 0...text.utf16.count { _ = editing.deleteForward(NSRange(location: location, length: 0)) }
    }

    @Test func voiceOverHearsTheNumbersAndNothingMoves() {
        let text = "№\tun\n\t№\tsous\n№\tdeux\n☐\tfaire"
        let spoken = NoteLine.spoken(text)
        #expect(spoken == "1\tun\n\t1\tsous\n2\tdeux\n☐\tfaire")
        let long = Array(repeating: "№\ta", count: 60).joined(separator: "\n")
        #expect(NoteLine.spoken(long).utf16.count == long.utf16.count)
        #expect(NoteLine.spoken("le № 5") == "le № 5")
    }

    @Test func aBoxIsTickedWithoutMovingTheCursor() {
        #expect(after("un|\n☐\tdeux") { $0.tick(at: 4, keeping: $1) } == "un|\n☑\tdeux")
        #expect(after("•\tun|") { $0.tick(at: 0, keeping: $1) } == nil)
    }

    @Test func theCursorNeverStopsInsideAMark() {
        let editing = NoteEditing("un\n•\tdeux")
        func place(_ location: Int, from old: Int) -> Int {
            editing.selection(NSRange(location: location, length: 0), from: NSRange(location: old, length: 0)).location
        }
        #expect(place(3, from: 0) == 5)
        #expect(place(4, from: 5) == 2)
        #expect(place(3, from: 2) == 5)
        #expect(NoteEditing("•\tun").selection(NSRange(location: 1, length: 0), from: NSRange(location: 2, length: 0)).location == 2)
        #expect(editing.selection(NSRange(location: 4, length: 3), from: NSRange(location: 4, length: 0)) == NSRange(location: 3, length: 4))
        #expect(editing.selection(NSRange(location: 0, length: 4), from: NSRange(location: 0, length: 0)) == NSRange(location: 0, length: 5))
    }
}
