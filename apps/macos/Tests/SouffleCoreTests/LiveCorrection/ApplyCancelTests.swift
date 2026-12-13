import Foundation
import Testing
@testable import SouffleCore

/// Pendant qu'une correction s'applique, toute touche qui atteint l'app l'annule, Tab compris ; et rien n'est collé
/// ailleurs que dans le champ lu (relecture de 2026-12-12, deux constats critiques).
@Suite("ApplyCancel")
struct ApplyCancelTests {
    typealias Machine = LiveCorrectionMachine

    @Test("A plain Tab reached the app unless the armed tap swallowed it (not a repeat, within the lease)")
    func tabReachedApp() {
        #expect(!ApplyCancelRule.plainTabReachedApp(at: 1.0, swallowable: true, armedUntil: 1.5))
        #expect(ApplyCancelRule.plainTabReachedApp(at: 1.5, swallowable: true, armedUntil: 1.5))
        #expect(ApplyCancelRule.plainTabReachedApp(at: 1.0, swallowable: false, armedUntil: 1.5))
        #expect(ApplyCancelRule.plainTabReachedApp(at: 1.0, swallowable: true, armedUntil: 0))
    }

    @Test("Before Cmd+V and before every selection write: only into the field that was read, neither secure nor under secure input")
    func beforePaste() {
        #expect(!ApplyCancelRule.cancelsWrite(focusIsReadField: true, subrole: nil, secureInput: false))
        #expect(!ApplyCancelRule.cancelsWrite(focusIsReadField: true, subrole: "AXTextArea", secureInput: false))
        #expect(ApplyCancelRule.cancelsWrite(focusIsReadField: false, subrole: nil, secureInput: false))
        #expect(ApplyCancelRule.cancelsWrite(focusIsReadField: true, subrole: "AXSecureTextField", secureInput: false))
        #expect(ApplyCancelRule.cancelsWrite(focusIsReadField: true, subrole: nil, secureInput: true))
    }

    @Test("Focus after the paste: an unanswered query is unknown, not moved; secure input is always elsewhere")
    func focusKnownOrNot() {
        #expect(ApplyCancelRule.focus(focusedIsReadField: true, subrole: nil, secureInput: false) == .onReadField)
        #expect(ApplyCancelRule.focus(focusedIsReadField: false, subrole: nil, secureInput: false) == .elsewhere)
        #expect(ApplyCancelRule.focus(focusedIsReadField: true, subrole: "AXSecureTextField", secureInput: false) == .elsewhere)
        #expect(ApplyCancelRule.focus(focusedIsReadField: nil, subrole: nil, secureInput: false) == .unknown)
        #expect(ApplyCancelRule.focus(focusedIsReadField: nil, subrole: nil, secureInput: true) == .elsewhere)
    }

    @Test("applying (Tab accept) × the swallowed Tab's own copy → nothing; × a new Tab → cancel, no replay")
    func tabDuringTabAccept() {
        var machine = Machine()
        let token = LiveCorrectionMachineTests.showing(&machine)
        _ = machine.acceptGesture(swallowedAt: 2.2)
        #expect(machine.plainTab(at: 2.15, swallowable: true).isEmpty)
        #expect(machine.plainTab(at: 2.3, swallowable: true) == [.cancelApply(token: token)])
    }

    @Test("applying (right ⌥ accept) × a plain Tab → cancel, even inside the lease the suggestion had")
    func tabDuringPassiveAccept() {
        var machine = Machine()
        let token = LiveCorrectionMachineTests.showing(&machine)
        _ = machine.acceptGesture(swallowedAt: nil)
        #expect(machine.plainTab(at: 2.1, swallowable: true) == [.cancelApply(token: token)])
    }

    @Test("Automatic paste × a plain Tab → cancel")
    func tabDuringAutomatic() {
        var machine = Machine(mode: .automatic)
        let (token, _) = LiveCorrectionAutomaticTests.replied(&machine)
        #expect(machine.plainTab(at: 2.5, swallowable: true) == [.cancelApply(token: token)])
    }

    @Test("applying × Escape → cancel like any key")
    func escapeDuringApply() {
        var machine = Machine()
        let token = LiveCorrectionMachineTests.showing(&machine)
        _ = machine.acceptGesture(swallowedAt: nil)
        #expect(machine.escape(at: 2.3) == [.cancelApply(token: token)])
    }

    @Test("showing × Escape → dismissed and ignored, as before")
    func escapeWhileShowing() {
        var machine = Machine()
        _ = LiveCorrectionMachineTests.showing(&machine)
        #expect(LiveCorrectionMachineTests.hidesAndIgnores(machine.escape(at: 2.3)))
    }

    @Test("Escape while the field is being read is a key: the read is dropped, nothing shows and no tap is armed")
    func escapeWhileReading() {
        var machine = Machine()
        _ = machine.keystroke(at: 0)
        guard case .readField(let token) = machine.tick(at: 1).first else { Issue.record("no read"); return }
        _ = machine.escape(at: 1.05)
        #expect(machine.fieldRead(LiveCorrectionMachineTests.field(), token: token, at: 1.1).isEmpty)
    }

    @Test("A Tab that reached the app while a suggestion shows is a key: the suggestion leaves, nothing is accepted after")
    func tabBeforeAccept() {
        var machine = Machine()
        _ = LiveCorrectionMachineTests.showing(&machine)
        #expect(machine.plainTab(at: 2.2, swallowable: false) == [.hide, .disarm])
        #expect(machine.acceptGesture(swallowedAt: 3) == [.replayAcceptKey])
        #expect(machine.acceptGesture(swallowedAt: nil).isEmpty)
    }

    @Test("A Tab swallowed by the armed tap, seen before its accept signal, does not block the accept")
    func swallowedTabSeenFirst() {
        var machine = Machine()
        _ = LiveCorrectionMachineTests.showing(&machine)
        #expect(machine.plainTab(at: 2.2, swallowable: true).isEmpty)
        #expect(machine.acceptGesture(swallowedAt: 2.21).contains { if case .apply = $0 { true } else { false } })
    }

    /// Une zone de texte web (Chrome) compte la sélection sans les sauts de ligne du texte : mêmes nombres, autres mots.
    @Test("In a web page, pasting needs the very words selected, not just the same offsets")
    func selectionIsPlaced() {
        func isPlaced(_ selection: Range<Int>?, _ text: String?, isWeb: Bool) -> Bool {
            ApplyCancelRule.selectionIsPlaced(wanted: 17..<22, original: "envoi", selection: selection, selectedText: text, isWeb: isWeb)
        }
        #expect(isPlaced(17..<22, "envoi", isWeb: true))
        #expect(!isPlaced(17..<22, "nvoi ", isWeb: true))
        #expect(!isPlaced(17..<22, nil, isWeb: true))
        #expect(!isPlaced(40..<40, "", isWeb: true))
        // Une app native compte comme son texte, déjà vérifié : un texte sélectionné absent ne la bloque pas, un autre si.
        #expect(isPlaced(17..<22, nil, isWeb: false))
        #expect(isPlaced(17..<22, "", isWeb: false))
        #expect(!isPlaced(17..<22, "nvoi ", isWeb: false))
        #expect(!isPlaced(40..<40, nil, isWeb: false))
    }

    /// Sélectionner pour voir n'est pas possible : la touche suivante effacerait les mauvais mots (relecture du 2026-12-13).
    @Test("In a web page, only the first line is aimed at; no answer is never taken for a native field")
    func canAim() {
        func canAim(after before: String, line: String = "je pense que les envoi sont parti", isWeb: Bool?) -> Bool {
            let value = before + line
            let start = before.utf16.count
            let field = FieldSnapshot(bundleID: nil, fieldID: 1, value: value, cursorUTF16: value.utf16.count, window: 2_000)
            return ApplyCancelRule.canAim(in: TextBlock(text: line, utf16Range: start..<value.utf16.count), of: field, isWeb: isWeb)
        }
        #expect(canAim(after: "", isWeb: true))
        #expect(!canAim(after: "Bonjour,\n", isWeb: true))
        #expect(!canAim(after: "Bonjour,\r\n", isWeb: true))
        #expect(!canAim(after: String(repeating: "b", count: 3_000) + "\n", isWeb: true))
        #expect(canAim(after: "Bonjour,\n", isWeb: false))
        #expect(!canAim(after: "", isWeb: nil))
        // Une image dans la ligne décale elle aussi les positions.
        #expect(!canAim(after: "", line: "voici \u{FFFC} les envoi", isWeb: true))
    }

    @Test("One timestamp for the last key: typing waits on it, and the pause is measured from it")
    func oneTimestamp() {
        var machine = Machine()
        _ = machine.keystroke(at: 0)
        _ = machine.escape(at: 0.5)
        #expect(machine.tick(at: 1.0).isEmpty)
        #expect(machine.tick(at: 1.3) == [.readField(token: 1)])
    }

    @Test("A Tab that reaches the app moves on: no read starts in the field it lands in")
    func tabStartsNoRead() {
        var machine = Machine()
        _ = machine.keystroke(at: 0)
        _ = machine.plainTab(at: 0.5, swallowable: false)
        #expect(!machine.needsTick)
        #expect(machine.tick(at: 2).isEmpty)
    }

    @Test("The swallowed Tab is replayed only if Cmd+V never left: after the paste, it would land after the correction")
    func replayOnlyBeforePaste() {
        #expect(ApplyCancelRule.replaysSwallowedTab(after: .stale))
        // Le texte corrigé est à coller ici : un Tab rendu sortirait du champ.
        #expect(!ApplyCancelRule.replaysSwallowedTab(after: .refused))
        #expect(ApplyCancelRule.replaysSwallowedTab(after: .cancelled))
        #expect(!ApplyCancelRule.replaysSwallowedTab(after: .applied))
        #expect(!ApplyCancelRule.replaysSwallowedTab(after: .cancelledWithoutTab))
    }

    @Test("applying × cancelled after the paste (focus left while the cursor was restored) → nothing is replayed")
    func noReplayAfterPaste() {
        var machine = Machine()
        let token = LiveCorrectionMachineTests.showing(&machine)
        _ = machine.acceptGesture(swallowedAt: 3)
        #expect(machine.applyFinished(token: token, outcome: .cancelledWithoutTab, at: 3).isEmpty)
    }
}
