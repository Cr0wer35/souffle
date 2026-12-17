import Foundation
import Testing
@testable import SouffleCore

@Suite("A correction asked on the selected text")
struct SelectionCorrectionTests {
    /// `field` with the selection between two « | ».
    private func reading(_ field: String) -> SelectionLines.Reading {
        let parts = field.components(separatedBy: "|")
        return SelectionLines.read(parts[1], start: parts[0].utf16.count, in: parts.joined())
    }

    private func lines(_ field: String) throws -> SelectionLines {
        guard case .lines(let lines) = reading(field) else { throw Missing() }
        return lines
    }

    /// The reply as the model gives it: each line behind its number.
    private func numbered(_ lines: String) -> String {
        lines.components(separatedBy: "\n").enumerated().map { "[\($0.offset + 1)] \($0.element)" }.joined(separator: "\n")
    }

    private func correction(_ field: String, _ reply: String, style: AppStyle = .message, extras: CorrectionExtras = [],
                            rewrites: Bool = false) throws -> SelectionCorrection {
        let outcome = try lines(field).outcome(of: CorrectionReply(shouldCorrect: true, corrected: numbered(reply)), style: style,
                                               extras: extras, rewrites: rewrites)
        guard case .corrected(let correction) = outcome else { throw Missing() }
        return correction
    }

    private struct Missing: Error {}

    // MARK: - Reading

    @Test("Each line is a block at its own place in the field, without the spaces around it nor the empty lines")
    func splits() throws {
        let field = "Bonjour,|\n\n  - un premié point \n- 🎉 un second|, fin"
        let found = try lines(field)
        let whole = field.replacingOccurrences(of: "|", with: "")
        #expect(found.blocks.map(\.text) == ["- un premié point", "- 🎉 un second"])
        for block in found.blocks {
            #expect((whole as NSString).substring(with: NSRange(block.utf16Range)) == block.text)
        }
        #expect(found.request == "[1] - un premié point\n[2] - 🎉 un second")
    }

    @Test("Windows and Unicode line breaks count as one break, at the right place")
    func otherBreaks() throws {
        let found = try lines("|un\r\ndeux\u{2028}trois|")
        #expect(found.blocks.map(\.utf16Range) == [0..<2, 4..<8, 9..<14])
        #expect(found.request == "[1] un\n[2] deux\n[3] trois")
    }

    @Test("Nothing to send without a letter; too long past 2 000 characters")
    func limits() {
        #expect(reading("a|12 34 \n …|b") == .nothing)
        #expect(reading("a|\(String(repeating: "é", count: 2001))|b") == .tooLong)
        guard case .lines = reading("a|\(String(repeating: "é", count: 2000))|b") else { Issue.record("2 000 is allowed"); return }
    }

    // MARK: - What changes

    @Test("Only the lines that change are pasted, the last one first, each at the place it has at that moment")
    func lastLineFirst() throws {
        let field = "Salut |je suis allé a Lyon\ntout va bien\nils mange bien|, voilà"
        let correction = try correction(field, "je suis allé à Lyon\ntout va bien\nils mangent bien")
        #expect(correction.steps.map(\.expected.text) == ["ils mange bien", "je suis allé a Lyon"])
        var text = field.replacingOccurrences(of: "|", with: "")
        for step in correction.steps {
            #expect((text as NSString).substring(with: NSRange(step.expected.utf16Range)) == step.expected.text)
            text = (text as NSString).replacingCharacters(in: NSRange(step.edit.utf16Range), with: step.edit.replacement)
        }
        #expect(text == "Salut je suis allé à Lyon\ntout va bien\nils mangent bien, voilà")
        #expect(correction.corrected == "je suis allé à Lyon\ntout va bien\nils mangent bien")
        // Between two pastes the cursor stays near the next line; at the end it is behind the selection.
        #expect(correction.steps.last?.cursorAfter == "Salut je suis allé à Lyon\ntout va bien\nils mangent bien".utf16.count)
    }

    @Test("No paste ever contains a line break")
    func neverABreak() throws {
        let correction = try correction("|un premié\r\nun segond|", "un premier\nun second")
        #expect(correction.steps.count == 2)
        #expect(correction.steps.allSatisfy { !$0.edit.replacement.contains(where: \.isNewline) && !$0.expected.text.contains(where: \.isNewline) })
        #expect(correction.corrected == "un premier\r\nun second")
    }

    @Test("A place the app does not tell: the corrected text is there, with nothing to paste")
    func unknownPlace() throws {
        guard case .lines(let lines) = SelectionLines.read("ils mange", start: nil, in: "") else { throw Missing() }
        guard case .corrected(let correction) = lines.outcome(of: CorrectionReply(shouldCorrect: true, corrected: "[1] ils mangent"),
                                                             style: .mail, extras: [], rewrites: false) else { throw Missing() }
        #expect(correction.corrected == "ils mangent")
        #expect(correction.steps.isEmpty)
    }

    @Test("A line lost or added by the model: nothing is shown")
    func linesMustMatch() throws {
        let found = try lines("|un premié\nun segond|")
        for reply in ["un premier\nun second", "[1] un premier", "[2] un premier\n[1] un second", "[1] un premier\n[1] un second",
                      "[1] un premier\n[2] un second\n[3] un troisième", "[1] un premier\n[2]"] {
            #expect(found.outcome(of: CorrectionReply(shouldCorrect: true, corrected: reply), style: .message, extras: [],
                                  rewrites: false) == .unreadable)
        }
        #expect(found.outcome(of: nil, style: .message, extras: [], rewrites: false) == .unreadable)
        #expect(found.outcome(of: CorrectionReply(shouldCorrect: false, corrected: ""), style: .message, extras: [],
                              rewrites: false) == .clean)
        #expect(found.outcome(of: CorrectionReply(shouldCorrect: true, corrected: "[1] un premié\n\n[2] un segond"), style: .message,
                              extras: [], rewrites: false) == .clean)
    }

    @Test("A long line the model cut in two is put back together")
    func cutByTheModel() throws {
        let outcome = try lines("|un premié. la suite\nun segond|").outcome(
            of: CorrectionReply(shouldCorrect: true, corrected: "[1] un premier.\nla suite\n[2] un second"), style: .message, extras: [],
            rewrites: false)
        guard case .corrected(let correction) = outcome else { throw Missing() }
        #expect(correction.corrected == "un premier. la suite\nun second")
    }

    @Test("Without your own instructions, a rewritten line is not a correction")
    func rewrites() throws {
        let field = "|tu peux venir demain ?|", reply = "Seriez-vous disponible dans la journée ?"
        #expect(try lines(field).outcome(of: CorrectionReply(shouldCorrect: true, corrected: "[1] " + reply), style: .message,
                                         extras: [], rewrites: false) == .unreadable)
        #expect(try correction(field, reply, rewrites: true).corrected == "Seriez-vous disponible dans la journée ?")
    }

    @Test("Words cut out of a sentence get neither a capital nor a final mark, even in a mail")
    func insideALine() throws {
        #expect(try correction("Je crois que |les test avance bien| depuis hier", "Les tests avancent bien.", style: .mail,
                               extras: .punctuation).corrected == "les tests avancent bien")
        #expect(try correction("|les test avance bien|", "Les tests avancent bien.", style: .mail,
                               extras: .punctuation).corrected == "Les tests avancent bien.")
    }

    @Test("The words to leave as they are stay, line by line")
    func filtered() throws {
        let outcome = try lines("|le front et le bak\nils mange|").outcome(
            of: CorrectionReply(shouldCorrect: true, corrected: "[1] le front et le back\n[2] ils mangent"), style: .message, extras: [],
            rewrites: false) { CorrectionFilter.apply($0, to: $1, dictionary: ["bak"], memory: CorrectionMemory()) }
        guard case .corrected(let correction) = outcome else { throw Missing() }
        #expect(correction.corrected == "le front et le bak\nils mangent")
    }

    // MARK: - The card

    @Test("A short text is shown whole")
    func shortCard() throws {
        let correction = try correction("|ils mange bien\ntout va bien|", "ils mangent bien\ntout va bien")
        #expect(correction.excerpt.text == "ils mange bien\ntout va bien")
        #expect(!correction.excerpt.isPartial)
    }

    @Test("A long text is shown around its changes, and every change shown is the real one")
    func longCard() throws {
        let filler = String(repeating: "une phrase qui ne change pas du tout. ", count: 14)
        let correction = try correction("|\(filler)ils mange bien. \(filler)\nles test|", "\(filler)ils mangent bien. \(filler)\nles tests")
        let excerpt = correction.excerpt
        #expect(excerpt.isPartial)
        #expect(excerpt.text.count < 300)
        #expect(excerpt.changes.map { (excerpt.text as NSString).substring(with: NSRange($0.utf16Range)) } == ["mange", "test"])
        #expect(excerpt.changes.map(\.replacement) == ["mangent", "tests"])
        #expect(excerpt.text.hasPrefix("…"))
        #expect(excerpt.text.hasSuffix(" …\nles test"))
    }

    @Test("Many changes: the card stops growing")
    func manyChanges() throws {
        let typed = Array(repeating: "ils mange bien tous les jours de la semaine", count: 40).joined(separator: "\n")
        let correction = try correction("|\(typed)|", typed.replacingOccurrences(of: "mange", with: "mangent"))
        #expect(correction.changes.count == 40)
        #expect(correction.excerpt.changes.count < 15)
        #expect(correction.excerpt.text.hasSuffix("…"))
    }
}
