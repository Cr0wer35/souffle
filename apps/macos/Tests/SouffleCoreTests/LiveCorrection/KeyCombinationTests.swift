import Foundation
import Testing
@testable import SouffleCore

@Suite("KeyCombination")
struct KeyCombinationTests {
    private let shift: UInt = 0x0002_0000, control: UInt = 0x0004_0000, option: UInt = 0x0008_0000, command: UInt = 0x0010_0000

    private func typed(_ character: String?, _ flags: UInt, keyCode: UInt16 = 0x26,
                       taken: [KeyCombination] = []) -> Result<KeyCombination, KeyCombination.Refusal> {
        KeyCombination.typed(keyCode: keyCode, character: character, flags: flags, taken: taken)
    }

    @Test("Two modifiers, ⌘ or ⌃ among them, and a key: named as the Mac names them, whatever the side or Caps Lock")
    func accepted() throws {
        #expect(try typed("j", control | option).get().label == "⌃⌥J")
        #expect(try typed("j", shift | command | 0x0001_0008).get().label == "⇧⌘J")
        #expect(try typed(" ", control | command).get().label == "⌃⌘\u{00A0}Espace")
        #expect(try typed("\u{F708}", control | command).get().label == "⌃⌘F5")
        #expect(try typed("é", option | command).get().label == "⌥⌘É")
    }

    @Test("What types a character or belongs to every app is refused: ⌥ and ⇧ write on a French keyboard, ⌘C copies")
    func tooFewModifiers() {
        for flags in [0, shift, option, command, control, shift | option] {
            #expect(typed("j", flags) == .failure(.needsTwoModifiers))
        }
    }

    @Test("Keys without a name, system shortcuts and the search shortcut are refused")
    func refused() throws {
        for character in ["\u{1B}", "\r", "\t", "\u{7F}", "\u{F700}", "", nil] {
            #expect(typed(character, control | command) == .failure(.unusableKey))
        }
        #expect(typed("z", shift | command) == .failure(.taken))
        #expect(typed("q", control | command) == .failure(.taken))
        let search = try typed(" ", shift | command, keyCode: 0x31).get()
        #expect(typed(" ", shift | command, keyCode: 0x31, taken: [search]) == .failure(.taken))
    }

    @Test("Recognised by its key and its modifiers, no more, no less")
    func matches() throws {
        let combination = try typed("j", control | option).get()
        #expect(combination.matches(keyCode: 0x26, flags: control | option | 0x0001_0000))
        #expect(!combination.matches(keyCode: 0x26, flags: control | option | command))
        #expect(!combination.matches(keyCode: 0x27, flags: control | option))
    }

    @Test("The modifiers given to macOS are Carbon's")
    func carbon() throws {
        #expect(try typed("j", control | option).get().carbonModifiers == 0x1800)
        #expect(try typed("j", shift | command).get().carbonModifiers == 0x0300)
    }
}
