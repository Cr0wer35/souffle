import SouffleCore
import Testing

/// Valeurs brutes telles que les porte un événement flagsChanged (IOLLEvent.h), bit 0x100 compris.
private enum Raw {
    static let nonCoalesced: UInt = 0x100
    static let none: UInt = nonCoalesced
    static let fn: UInt = 0x80_0000
    static let leftControl: UInt = 0x4_0000 | 0x01
    static let rightControl: UInt = 0x4_0000 | 0x2000
    static let leftOption: UInt = 0x8_0000 | 0x20
    static let rightOption: UInt = 0x8_0000 | 0x40
    static let bothOptions: UInt = 0x8_0000 | 0x20 | 0x40
    static let leftCommand: UInt = 0x10_0000 | 0x08
    static let rightCommand: UInt = 0x10_0000 | 0x10
    static let bothCommands: UInt = 0x10_0000 | 0x08 | 0x10
}

@Suite("DictationKey")
struct DictationKeyTests {
    @Test("Unknown or missing preference falls back to fn")
    func storedValue() {
        #expect(DictationKey(storedValue: nil) == .fn)
        #expect(DictationKey(storedValue: "rightControl") == .fn)
        #expect(DictationKey(storedValue: "rightOption") == .rightOption)
        #expect(DictationKey(storedValue: "rightCommand") == .rightCommand)
    }

    @Test("Labels keep the key name and its side together")
    func labels() {
        #expect(DictationKey.fn.label == "fn")
        #expect(DictationKey.rightOption.label == "⌥\u{00A0}droite")
        #expect(DictationKey.rightCommand.label == "⌘\u{00A0}droite")
    }

    @Test("fn is down while its flag is set, up once it is cleared")
    func fnDownUp() {
        #expect(DictationKey.fn.isDown(modifierRawValue: Raw.none | Raw.fn))
        #expect(!DictationKey.fn.isDown(modifierRawValue: Raw.none))
    }

    @Test("Right option is down only with its right-side bit")
    func rightOptionDownUp() {
        #expect(DictationKey.rightOption.isDown(modifierRawValue: Raw.none | Raw.rightOption))
        #expect(!DictationKey.rightOption.isDown(modifierRawValue: Raw.none))
        // Jumelle de gauche seule, ou encore tenue après le relâchement de droite : pas enfoncée.
        #expect(!DictationKey.rightOption.isDown(modifierRawValue: Raw.none | Raw.leftOption))
        #expect(DictationKey.rightOption.isDown(modifierRawValue: Raw.none | Raw.bothOptions))
    }

    @Test("Right command is down only with its right-side bit")
    func rightCommandDownUp() {
        #expect(DictationKey.rightCommand.isDown(modifierRawValue: Raw.none | Raw.rightCommand))
        #expect(!DictationKey.rightCommand.isDown(modifierRawValue: Raw.none))
        #expect(!DictationKey.rightCommand.isDown(modifierRawValue: Raw.none | Raw.leftCommand)) // jumelle de gauche
        #expect(DictationKey.rightCommand.isDown(modifierRawValue: Raw.none | Raw.bothCommands))
    }

    @Test("A key never reads another key's flags")
    func noCrossTalk() {
        #expect(!DictationKey.fn.isDown(modifierRawValue: Raw.none | Raw.rightOption | Raw.rightCommand))
        #expect(!DictationKey.rightOption.isDown(modifierRawValue: Raw.none | Raw.fn | Raw.rightCommand))
        #expect(!DictationKey.rightCommand.isDown(modifierRawValue: Raw.none | Raw.fn | Raw.rightOption))
        // Bit de droite sans le drapeau commun : valeur incohérente, la touche n'est pas tenue.
        #expect(!DictationKey.rightOption.isDown(modifierRawValue: Raw.none | 0x40))
    }

    @Test("Control held with each key: the key stays down and control is detected", arguments: [
        (DictationKey.fn, Raw.fn), (.rightOption, Raw.rightOption), (.rightCommand, Raw.rightCommand),
    ])
    func controlWithEachKey(key: DictationKey, keyFlags: UInt) {
        let raw = Raw.none | keyFlags | Raw.leftControl
        #expect(key.isDown(modifierRawValue: raw))
        #expect(DictationKey.isControlDown(modifierRawValue: raw))
        #expect(DictationKey.isControlDown(modifierRawValue: Raw.none | keyFlags | Raw.rightControl))
        #expect(!DictationKey.isControlDown(modifierRawValue: Raw.none | keyFlags))
    }

    @Test("Polled state: released for sure only when the shared flag is gone")
    func mayBeDown() {
        // Le relevé hors événement peut ne pas porter les bits de côté : le drapeau commun suffit.
        #expect(DictationKey.rightOption.mayBeDown(modifierRawValue: 0x8_0000))
        #expect(!DictationKey.rightOption.mayBeDown(modifierRawValue: 0))
        #expect(DictationKey.rightCommand.mayBeDown(modifierRawValue: 0x10_0000))
        #expect(!DictationKey.rightCommand.mayBeDown(modifierRawValue: Raw.rightOption))
        #expect(DictationKey.fn.mayBeDown(modifierRawValue: Raw.fn))
        #expect(!DictationKey.fn.mayBeDown(modifierRawValue: Raw.leftControl))
    }
}
