import Testing
import SouffleCore

@Suite("CorrectionGesture")
struct CorrectionGestureTests {
    @Test("The correction gesture is never the dictation key", arguments: [
        (DictationKey.fn, CorrectionGesture.rightOption),
        (.rightOption, .rightCommand),
        (.rightCommand, .rightOption),
    ])
    func neverTheDictationKey(dictation: DictationKey, gesture: CorrectionGesture) {
        let chosen = CorrectionGesture.for(dictationKey: dictation)
        #expect(chosen == gesture)
        #expect(chosen.keyCode != dictation.keyCode)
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
