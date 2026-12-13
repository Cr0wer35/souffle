import Testing
@testable import SouffleCore

/// Un texte dicté où l'on n'a rien tapé ne part jamais. Relecture du 2026-12-13 : une flèche suffisait à envoyer une
/// autre ligne de la même dictée.
@Suite("Dictated lines are never sent on their own")
struct DictatedLinesTests {
    typealias Machine = LiveCorrectionMachine

    static let first = "Voici la première ligne dictée."
    static let second = "Et voici la seconde ligne dictée."

    private static func field(_ text: String, cursor: Int) -> FieldSnapshot {
        FieldSnapshot(bundleID: "com.apple.notes", fieldID: 7, text: text, cursorUTF16: cursor)
    }

    /// Une dictée vient de finir.
    private static func afterDictation() -> Machine {
        var machine = Machine()
        _ = machine.suspend()
        _ = machine.resume(at: 1)
        return machine
    }

    /// Une frappe, la pause, la lecture : les actions de la lecture.
    private static func typeAndRead(_ machine: inout Machine, _ field: FieldSnapshot, at time: Double) -> [Machine.Action] {
        _ = machine.keystroke(at: time)
        guard case .readField(let token) = machine.tick(at: time + 1).first else { Issue.record("no read"); return [] }
        return machine.fieldRead(field, token: token, at: time + 1.1)
    }

    @Test("Arrows and shortcuts alone never read the field", arguments: [TypingKeyRule.Kind.navigation, .shortcut])
    func noRead(kind: TypingKeyRule.Kind) {
        var machine = Self.afterDictation()
        #expect(machine.keystroke(at: 2, kind: kind).isEmpty)
        #expect(machine.tick(at: 5).isEmpty)
        #expect(!machine.needsTick)
    }

    @Test("Escape and ⌘Z with nothing shown never read the field either")
    func escapeAndUndo() {
        var machine = Self.afterDictation()
        _ = machine.escape(at: 2)
        _ = machine.undo(at: 3)
        #expect(machine.tick(at: 6).isEmpty)
    }

    @Test("Typing then an arrow: the line reached is not read; typing then ⌘S: the line typed is")
    func afterTyping() {
        var machine = Machine()
        _ = machine.keystroke(at: 2)
        _ = machine.keystroke(at: 2.1, kind: .navigation)
        #expect(machine.tick(at: 5).isEmpty)
        _ = machine.keystroke(at: 6)
        _ = machine.keystroke(at: 6.1, kind: .shortcut)
        #expect(machine.tick(at: 8).count == 1)
    }

    @Test("After a dictation of two lines, the other line is not sent as dictated, only once typed in", arguments: ["\n", "\n\n"])
    func otherLine(separator: String) {
        var machine = Self.afterDictation()
        let text = Self.first + separator + Self.second
        #expect(Self.typeAndRead(&machine, Self.field(text, cursor: text.utf16.count), at: 2).isEmpty)
        // Un caractère tapé puis effacé sur la première ligne : elle est telle que dictée.
        #expect(Self.typeAndRead(&machine, Self.field(text, cursor: 5), at: 5).isEmpty)
        // Un Retour au milieu : deux morceaux de la dictée, aucun mot tapé.
        let cut = "Voici la première\nligne dictée." + separator + Self.second
        #expect(Self.typeAndRead(&machine, Self.field(cut, cursor: 3), at: 8).isEmpty)
        let typed = "Voici la toute première ligne dictée." + separator + Self.second
        #expect(Self.typeAndRead(&machine, Self.field(typed, cursor: 15), at: 11).count == 1)
    }

    @Test("Return after a dictation: the empty line takes the baseline, and the line typed next is sent")
    func nextLine() {
        var machine = Self.afterDictation()
        let dictated = Self.first + "\n"
        #expect(Self.typeAndRead(&machine, Self.field(dictated, cursor: dictated.utf16.count), at: 2).isEmpty)
        let text = dictated + "les enfant sont aller a la plage"
        let actions = Self.typeAndRead(&machine, Self.field(text, cursor: text.utf16.count), at: 5)
        guard case .request(_, let block) = actions.first else { Issue.record("no request"); return }
        #expect(block.text == "les enfant sont aller a la plage")
    }
}

@Suite("TypingKeyRule")
struct TypingKeyRuleTests {
    private static let command: UInt64 = 0x0010_0000, control: UInt64 = 0x0004_0000, option: UInt64 = 0x0008_0000
    /// Les flèches portent aussi ces deux drapeaux (pavé numérique, fn).
    private static let arrowFlags: UInt64 = 0x00A0_0000

    @Test("Letters, accents, Return and both deletes are typing")
    func typing() {
        for characters in ["a", "é", " ", "\r", "\u{7F}", "\u{F728}", "", nil] {
            #expect(TypingKeyRule.kind(characters: characters, flags: 0) == .typing)
        }
        #expect(TypingKeyRule.kind(characters: "5", flags: Self.option) == .typing)
    }

    @Test("Arrows, home, end and pages move the cursor, with or without a modifier")
    func navigation() {
        for characters in ["\u{F700}", "\u{F701}", "\u{F702}", "\u{F703}", "\u{F729}", "\u{F72B}", "\u{F72C}", "\u{F72D}"] {
            #expect(TypingKeyRule.kind(characters: characters, flags: Self.arrowFlags) == .navigation)
            #expect(TypingKeyRule.kind(characters: characters, flags: Self.arrowFlags | Self.command) == .navigation)
        }
    }

    @Test("⌘ and ⌃ are shortcuts")
    func shortcut() {
        #expect(TypingKeyRule.kind(characters: "v", flags: Self.command) == .shortcut)
        #expect(TypingKeyRule.kind(characters: "a", flags: Self.control) == .shortcut)
    }
}
