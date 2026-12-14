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

    /// Une dictée vient de coller `text`.
    private static func afterDictation(of text: String = first) -> Machine {
        var machine = Machine()
        _ = machine.suspend()
        machine.dictated(text)
        _ = machine.resume(at: 1)
        return machine
    }

    /// Une frappe, la pause, la lecture : les actions de la lecture.
    private static func typeAndRead(_ machine: inout Machine, _ field: FieldSnapshot, at time: Double) -> [Machine.Action] {
        _ = machine.keystroke(at: time)
        guard case .readField(let token) = machine.tick(at: time + 1).first else { Issue.record("no read"); return [] }
        return machine.fieldRead(field, token: token, at: time + 1.1)
    }

    @Test("Arrows and shortcuts alone never read the field", arguments: [TypingKeyRule.Kind.other, .neutral])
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

    /// La touche tapée attend encore sa pause : ce que ⌘V colle, ou la ligne qu'une flèche atteint, partirait avec elle.
    @Test("Typing then at once an arrow, ⌘V or ⌃N: nothing is read; typing then ⌘S: the line typed is")
    func afterTyping() {
        let others = [("\u{F700}", UInt64(0)), ("v", TypingKeyRule.command), ("z", TypingKeyRule.command), ("n", TypingKeyRule.control)]
        for (characters, flags) in others {
            var machine = Machine()
            _ = machine.keystroke(at: 2)
            _ = machine.keystroke(at: 2.1, kind: TypingKeyRule.kind(characters: characters, flags: flags))
            #expect(machine.tick(at: 5).isEmpty, "\(characters)")
        }
        var undone = Machine()
        _ = undone.keystroke(at: 2)
        _ = undone.undo(at: 2.1)
        #expect(undone.tick(at: 5).isEmpty)
        var saved = Machine()
        _ = saved.keystroke(at: 2)
        _ = saved.keystroke(at: 2.1, kind: TypingKeyRule.kind(characters: "s", flags: TypingKeyRule.command))
        #expect(saved.tick(at: 5).count == 1)
    }

    @Test("After a dictation of two lines, the other line is not sent as dictated, only once typed in", arguments: ["\n", "\n\n"])
    func otherLine(separator: String) {
        let text = Self.first + separator + Self.second
        var machine = Self.afterDictation(of: text)
        #expect(Self.typeAndRead(&machine, Self.field(text, cursor: text.utf16.count), at: 2).isEmpty)
        // Un caractère tapé puis effacé sur la première ligne : elle est telle que dictée.
        #expect(Self.typeAndRead(&machine, Self.field(text, cursor: 5), at: 5).isEmpty)
        // Un Retour au milieu : deux morceaux de la dictée, aucun mot tapé.
        let cut = "Voici la première\nligne dictée." + separator + Self.second
        #expect(Self.typeAndRead(&machine, Self.field(cut, cursor: 3), at: 8).isEmpty)
        let typed = "Voici la toute première ligne dictée." + separator + Self.second
        #expect(Self.typeAndRead(&machine, Self.field(typed, cursor: 15), at: 11).count == 1)
    }

    /// Relecture du 2026-12-13 : une lettre effacée au milieu suffisait à envoyer la dictée.
    @Test("Erasing in a dictated line, or a space at its end, types no word: it is not sent")
    func erased() {
        var machine = Self.afterDictation()
        #expect(Self.typeAndRead(&machine, Self.field(Self.first, cursor: 5), at: 2).isEmpty)
        for (index, text) in ["Voici la premire ligne dictée.", "Voici la ligne dictée.", Self.first + " "].enumerated() {
            #expect(Self.typeAndRead(&machine, Self.field(text, cursor: 12), at: Double(5 + 3 * index)).isEmpty, "\(text)")
        }
        #expect(Self.typeAndRead(&machine, Self.field("Voici la dernière ligne dictée.", cursor: 12), at: 20).count == 1)
    }

    @Test("Two dictated lines joined with Backspace are still dictated", arguments: ["", " "])
    func joined(separator: String) {
        let dictated = Self.first + "\n" + Self.second + "\nUne dernière ligne dictée."
        var machine = Self.afterDictation(of: dictated)
        #expect(Self.typeAndRead(&machine, Self.field(dictated, cursor: 5), at: 2).isEmpty)
        let text = Self.first + separator + Self.second + "\nUne dernière ligne dictée."
        #expect(Self.typeAndRead(&machine, Self.field(text, cursor: 12), at: 5).isEmpty)
        let typed = Self.first + " Sinon " + Self.second
        #expect(Self.typeAndRead(&machine, Self.field(typed, cursor: 12), at: 8).count == 1)
    }

    @Test("A short line typed after a long dictation is not taken for a piece of it")
    func shortLineAfterLongDictation() {
        let long = String(repeating: "Nous avons relu ensemble le dossier du client avant de partir. ", count: 8)
        var machine = Self.afterDictation(of: long)
        #expect(Self.typeAndRead(&machine, Self.field(long, cursor: 5), at: 2).isEmpty)
        let text = long + "\nje te vois demain"
        #expect(Self.typeAndRead(&machine, Self.field(text, cursor: text.utf16.count), at: 5).count == 1)
    }

    /// Mathis, 2026-12-14 : dicté dans une app, puis tapé dans WhatsApp et dans Slack, rien n'était corrigé.
    @Test("Dictated in one app, typed in another: the first line typed there is sent")
    func typedElsewhere() {
        var machine = Self.afterDictation()
        let typed = FieldSnapshot(bundleID: "net.whatsapp.WhatsApp", fieldID: 3, text: "je te renvoi sa demain matin", cursorUTF16: 28)
        #expect(Self.typeAndRead(&machine, typed, at: 60).count == 1)
    }

    @Test("Typed right after a dictation, on the same line: the line is sent at the first pause")
    func typedOnTheSameLine() {
        var machine = Self.afterDictation()
        let text = Self.first + " je te renvoi sa demain"
        #expect(Self.typeAndRead(&machine, Self.field(text, cursor: text.utf16.count), at: 2).count == 1)
    }

    @Test("After the one hour pause, which dictated nothing, the first line typed is sent")
    func afterPause() {
        var machine = Machine()
        _ = machine.suspend()
        _ = machine.resume(at: 1)
        #expect(Self.typeAndRead(&machine, Self.field("je te renvoi sa demain", cursor: 22), at: 2).count == 1)
    }

    @Test("The app changed the spaces or the apostrophes of what was pasted: still dictated")
    func changedByTheApp() {
        var machine = Self.afterDictation(of: "C’est prêt\u{00A0}: on l’envoie à 14\u{202F}h.")
        #expect(Self.typeAndRead(&machine, Self.field("C'est prêt : on l'envoie à 14 h.", cursor: 5), at: 2).isEmpty)
    }

    @Test("Return after a dictation: the empty line asks nothing, and the line typed next is sent")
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
    private static let option: UInt64 = 0x0008_0000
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
            #expect(TypingKeyRule.kind(characters: characters, flags: Self.arrowFlags) == .other)
            #expect(TypingKeyRule.kind(characters: characters, flags: Self.arrowFlags | TypingKeyRule.command) == .other)
        }
    }

    @Test("⌘ and ⌃ shortcuts are not typing; only ⌘S is known to leave text and cursor alone")
    func shortcuts() {
        #expect(TypingKeyRule.kind(characters: "v", flags: TypingKeyRule.command) == .other)
        #expect(TypingKeyRule.kind(characters: "a", flags: TypingKeyRule.control) == .other)
        #expect(TypingKeyRule.kind(characters: "s", flags: TypingKeyRule.command) == .neutral)
        #expect(TypingKeyRule.kind(characters: "s", flags: TypingKeyRule.control) == .other)
    }
}
