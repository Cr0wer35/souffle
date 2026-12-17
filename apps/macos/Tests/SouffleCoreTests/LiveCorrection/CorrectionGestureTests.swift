import Foundation
import Testing
import SouffleCore

@Suite("CorrectionGesture")
struct CorrectionGestureTests {
    @Test("The chosen key, never the dictation key: the other one of the right hand takes over", arguments: [
        (DictationKey.fn, nil, CorrectionGesture.rightOption),
        (.rightOption, nil, .rightCommand),
        (.rightCommand, nil, .rightOption),
        (.fn, .rightCommand, .rightCommand),
        (.rightCommand, .rightCommand, .rightOption),
        (.rightOption, .rightOption, .rightCommand),
    ] as [(DictationKey, CorrectionGesture?, CorrectionGesture)])
    func neverTheDictationKey(dictation: DictationKey, chosen: CorrectionGesture?, gesture: CorrectionGesture) {
        let used = CorrectionGesture.used(chosen: chosen, dictationKey: dictation)
        #expect(used == gesture)
        #expect(used.keyCode != dictation.keyCode)
    }

    @Test("A combination is declared to macOS, never watched as a key tapped alone, and survives a relaunch")
    func combination() throws {
        let keys = try KeyCombination.typed(keyCode: 0x26, character: "j", flags: 0x000C_0000).get()
        for dictation in DictationKey.allCases {
            #expect(CorrectionGesture.used(chosen: .combination(keys), dictationKey: dictation) == .combination(keys))
        }
        let gesture = CorrectionGesture.combination(keys)
        #expect(gesture.keyCode == nil)
        #expect(!gesture.isDown(modifierRawValue: 0x0008_0040))
        #expect(gesture.label == "⌃⌥J")
        #expect(try JSONDecoder().decode(CorrectionGesture.self, from: JSONEncoder().encode(gesture)) == gesture)
    }

    @Test("Key codes and labels of the physical keys")
    func keys() {
        #expect(CorrectionGesture.rightOption.keyCode == ModifierTap.rightOption)
        #expect(CorrectionGesture.rightCommand.keyCode == 0x36)
        #expect(CorrectionGesture.rightOption.label == "⌥\u{00A0}droite")
        #expect(CorrectionGesture.rightCommand.label == "⌘\u{00A0}droite")
    }

    @Test("Down only with the right-hand bit: the left twin never counts")
    func side() {
        // NX_ALTERNATEMASK | NX_DEVICERALTKEYMASK, puis ⌥ gauche seule (NX_DEVICELALTKEYMASK).
        #expect(CorrectionGesture.rightOption.isDown(modifierRawValue: 0x0008_0040))
        #expect(!CorrectionGesture.rightOption.isDown(modifierRawValue: 0x0008_0020))
        #expect(CorrectionGesture.rightCommand.isDown(modifierRawValue: 0x0010_0010))
        #expect(!CorrectionGesture.rightCommand.isDown(modifierRawValue: 0x0010_0008))
    }
}
