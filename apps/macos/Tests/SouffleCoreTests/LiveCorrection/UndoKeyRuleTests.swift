import Testing
import SouffleCore

/// ⌘Z après une correction automatique : reconnu par son caractère, jamais par sa position (AZERTY).
@Suite("UndoKeyRule")
struct UndoKeyRuleTests {
    static let command: UInt64 = 0x0010_0000
    static let shift: UInt64 = 0x0002_0000
    static let option: UInt64 = 0x0008_0000
    static let capsLock: UInt64 = 0x0001_0000

    @Test("⌘Z alone undoes; ⌘⇧Z (redo), ⌘⌥Z, Z without ⌘ and ⌘W do not")
    func undo() {
        #expect(UndoKeyRule.isUndo(characters: "z", flags: Self.command))
        #expect(UndoKeyRule.isUndo(characters: "z", flags: Self.command | Self.capsLock))
        #expect(!UndoKeyRule.isUndo(characters: "Z", flags: Self.command | Self.shift))
        #expect(!UndoKeyRule.isUndo(characters: "z", flags: Self.command | Self.option))
        #expect(!UndoKeyRule.isUndo(characters: "z", flags: 0))
        #expect(!UndoKeyRule.isUndo(characters: "w", flags: Self.command))
        #expect(!UndoKeyRule.isUndo(characters: nil, flags: Self.command))
    }
}
