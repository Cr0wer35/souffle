import Testing
@testable import SouffleCore

@Suite("FnStateMachine")
struct FnStateMachineTests {
    private func machine() -> FnStateMachine {
        FnStateMachine(timing: .init(tapMaximum: 0.25, doubleTapWindow: 0.35, chordWindow: 1.0))
    }

    @Test("Holding fn starts on press and finishes on release")
    func pushToTalk() {
        var fn = machine()
        #expect(fn.fnDown(at: 0) == [.start])
        #expect(fn.tick(at: 0.1).isEmpty) // encore un tap possible : rien de visible
        #expect(fn.tick(at: 0.3) == [.confirm]) // tenu au-delà d'un tap : c'est une dictée
        #expect(fn.tick(at: 0.5).isEmpty) // confirmé une seule fois
        #expect(fn.fnUp(at: 1.2) == [.finish])
        #expect(!fn.isCapturing)
    }

    @Test("A hold released before any tick is confirmed and finished together")
    func holdWithoutTick() {
        var fn = machine()
        _ = fn.fnDown(at: 0)
        #expect(fn.fnUp(at: 1.2) == [.confirm, .finish])
    }

    @Test("A lone short tap cancels once the double-tap window expires")
    func loneTapCancels() {
        var fn = machine()
        #expect(fn.fnDown(at: 0) == [.start])
        #expect(fn.fnUp(at: 0.1).isEmpty)
        #expect(fn.needsTick)
        #expect(fn.tick(at: 0.3).isEmpty)
        #expect(fn.tick(at: 0.5) == [.cancel])
        #expect(!fn.isCapturing)
    }

    @Test("Double tap locks hands-free, the next press finishes, its release is ignored")
    func doubleTapHandsFree() {
        var fn = machine()
        #expect(fn.fnDown(at: 0) == [.start])
        #expect(fn.fnUp(at: 0.1).isEmpty)
        #expect(fn.fnDown(at: 0.3) == [.confirm, .lockHandsFree])
        #expect(fn.fnUp(at: 0.4).isEmpty)
        #expect(fn.isCapturing)
        #expect(fn.fnDown(at: 12) == [.finish])
        #expect(fn.fnUp(at: 12.1).isEmpty)
        #expect(!fn.isCapturing)
        // Un nouvel appui repart normalement.
        #expect(fn.fnDown(at: 20) == [.start])
    }

    @Test("A second press after the window, without tick, cancels the first tap and starts again")
    func latePressRestarts() {
        var fn = machine()
        _ = fn.fnDown(at: 0)
        _ = fn.fnUp(at: 0.1)
        #expect(fn.fnDown(at: 2) == [.cancel, .start])
        #expect(fn.fnUp(at: 3) == [.confirm, .finish])
    }

    @Test("Duplicate events are ignored")
    func duplicatesIgnored() {
        var fn = machine()
        #expect(fn.fnUp(at: 0).isEmpty)
        _ = fn.fnDown(at: 1)
        #expect(fn.fnDown(at: 1.1).isEmpty)
    }

    @Test("Reset cancels an ongoing capture, and does nothing when idle")
    func resetCancels() {
        var fn = machine()
        #expect(fn.reset().isEmpty)
        _ = fn.fnDown(at: 0)
        #expect(fn.reset() == [.cancel])
        #expect(!fn.isCapturing)
    }

    @Test("fn used as a modifier (fn+Delete) cancels on release and is not counted as a tap")
    func chordIsNotATap() {
        var fn = machine()
        #expect(fn.fnDown(at: 0) == [.start])
        #expect(fn.otherKeyPressed(at: 0.05).isEmpty)
        #expect(fn.fnUp(at: 0.1) == [.cancel])
        // Second chord right after: no hands-free.
        #expect(fn.fnDown(at: 0.2) == [.start])
        #expect(fn.otherKeyPressed(at: 0.25).isEmpty)
        #expect(fn.fnUp(at: 0.3) == [.cancel])
        #expect(!fn.isCapturing)
    }

    @Test("Typing right after a short tap cancels the pending double tap")
    func typingAfterTapCancels() {
        var fn = machine()
        _ = fn.fnDown(at: 0)
        _ = fn.fnUp(at: 0.1)
        #expect(fn.otherKeyPressed(at: 0.15) == [.cancel])
        #expect(fn.fnDown(at: 0.2) == [.start]) // a new press starts normally, not hands-free
    }

    @Test("Typing during hands-free changes nothing")
    func typingDuringHandsFree() {
        var fn = machine()
        _ = fn.fnDown(at: 0)
        _ = fn.fnUp(at: 0.1)
        _ = fn.fnDown(at: 0.2)
        #expect(fn.otherKeyPressed(at: 3).isEmpty)
        #expect(fn.isCapturing)
    }

    @Test("A key pressed after a second of dictation does not throw it away")
    func keyDuringLongDictation() {
        var fn = machine()
        _ = fn.fnDown(at: 0)
        #expect(fn.tick(at: 0.3) == [.confirm])
        #expect(fn.otherKeyPressed(at: 4).isEmpty)
        #expect(fn.fnUp(at: 5) == [.finish])
    }

    @Test("Globe held past a tap then E (emoji) is still a shortcut, not a dictation")
    func heldChordIsAShortcut() {
        var fn = machine()
        _ = fn.fnDown(at: 0)
        #expect(fn.tick(at: 0.3) == [.confirm])
        #expect(fn.otherKeyPressed(at: 0.4).isEmpty)
        #expect(fn.fnUp(at: 0.6) == [.cancel])
        #expect(!fn.isCapturing)
    }

    @Test("A key brushed at the start does not throw away what is said next")
    func brushedKeyKeepsTheDictation() {
        var fn = machine()
        _ = fn.fnDown(at: 0)
        #expect(fn.tick(at: 0.3) == [.confirm])
        #expect(fn.otherKeyPressed(at: 0.7).isEmpty)
        #expect(fn.tick(at: 1.8).isEmpty) // already shown: nothing to announce twice
        #expect(fn.fnUp(at: 8) == [.finish])
    }

    @Test("A key pressed together with fn: the dictation shows once nothing else is typed")
    func keyPressedWithFn() {
        var fn = machine()
        _ = fn.fnDown(at: 0)
        #expect(fn.otherKeyPressed(at: 0.02).isEmpty)
        #expect(fn.needsTick)
        #expect(fn.tick(at: 0.5).isEmpty) // perhaps a shortcut: nothing shown, nothing sent
        #expect(fn.tick(at: 1.1) == [.confirm])
        #expect(fn.fnUp(at: 6) == [.finish])
    }

    @Test("Without any tick, time alone tells a brushed key from a shortcut")
    func brushedKeyWithoutTick() {
        var fn = machine()
        _ = fn.fnDown(at: 0)
        _ = fn.otherKeyPressed(at: 0.1)
        #expect(fn.fnUp(at: 5) == [.confirm, .finish])
    }

    @Test("Keys that follow each other while fn is held (fn+Delete repeating, fn+arrows) are a shortcut")
    func repeatedChordCancels() {
        var fn = machine()
        _ = fn.fnDown(at: 0)
        #expect(fn.otherKeyPressed(at: 0.1).isEmpty)
        #expect(fn.otherKeyPressed(at: 0.6).isEmpty)
        #expect(fn.otherKeyPressed(at: 1.2) == [.cancel])
        #expect(fn.otherKeyPressed(at: 1.3).isEmpty)
        #expect(fn.fnUp(at: 5).isEmpty)
        #expect(!fn.isCapturing)
    }

    @Test("Once the doubt is gone, no number of keys throws the dictation away")
    func keysAfterTheDoubt() {
        var fn = machine()
        _ = fn.fnDown(at: 0)
        _ = fn.tick(at: 0.3)
        _ = fn.otherKeyPressed(at: 0.5)
        for time in [3.0, 3.1, 3.2, 3.3] { #expect(fn.otherKeyPressed(at: time).isEmpty) }
        #expect(fn.fnUp(at: 3.4) == [.finish])
    }
}
