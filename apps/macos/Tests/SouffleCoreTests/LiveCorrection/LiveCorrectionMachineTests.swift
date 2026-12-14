import Testing
@testable import SouffleCore

/// Une ligne du tableau d'états par test : état de départ, événement, actions attendues, état d'arrivée.
@Suite("LiveCorrectionMachine")
struct LiveCorrectionMachineTests {
    /// Une suggestion vue s'en va sans être acceptée : cachée, tap désarmé, signalée ignorée.
    static func hidesAndIgnores(_ actions: [LiveCorrectionMachine.Action]) -> Bool {
        guard actions.count == 3, Array(actions.prefix(2)) == [.hide, .disarm], case .ignored = actions[2] else { return false }
        return true
    }

    typealias Machine = LiveCorrectionMachine

    static let typed = "Bon ben la je suis en train de bossé sur le projet."
    static let fixed = "Bon ben là je suis en train de bosser sur le projet."

    /// Le paragraphe tapé, précédé de 1 000 unités hors fenêtre, curseur en fin de paragraphe.
    static func field(_ text: String = typed, fieldID: Int = 7) -> FieldSnapshot {
        let window = "Avant.\n\n" + text
        return FieldSnapshot(bundleID: "com.apple.notes", fieldID: fieldID, text: window, textStartUTF16: 1_000,
                             isClippedBefore: true, cursorUTF16: 1_000 + window.utf16.count)
    }

    /// Frappe à t = 0, pause, lecture : la machine attend la réponse au jeton rendu.
    static func requesting(_ machine: inout Machine, field: FieldSnapshot = field()) -> UInt64 {
        _ = machine.keystroke(at: 0)
        guard case .readField(let token) = machine.tick(at: 1).first else { Issue.record("no read"); return 0 }
        _ = machine.fieldRead(field, token: token, at: 1.1)
        return token
    }

    /// Suggestion affichée à t = 2.
    static func showing(_ machine: inout Machine) -> UInt64 {
        let token = requesting(&machine)
        _ = machine.replyArrived(token: token, reply: CorrectionReply(shouldCorrect: true, corrected: fixed), at: 2)
        return token
    }

    // MARK: debounce et demande

    @Test("idle × keystroke → typing; no read before the pause")
    func typingWaits() {
        var machine = Machine()
        #expect(machine.keystroke(at: 0).isEmpty)
        #expect(machine.needsTick)
        #expect(machine.tick(at: 0.5).isEmpty)
    }

    @Test("typing × tick after the pause → readField")
    func pauseReads() {
        var machine = Machine()
        _ = machine.keystroke(at: 0)
        #expect(machine.tick(at: 0.8) == [.readField(token: 1)])
        #expect(!machine.needsTick)
    }

    @Test("reading × fieldRead with new words → request of the paragraph, absolute range")
    func requests() {
        var machine = Machine()
        _ = machine.keystroke(at: 0)
        _ = machine.tick(at: 1)
        let actions = machine.fieldRead(Self.field(), token: 1, at: 1.1)
        #expect(actions == [.request(token: 1, block: TextBlock(text: Self.typed, utf16Range: 1_008..<1_059))])
    }

    @Test("reading × fieldRead nil, unreliable cursor or old token → nothing")
    func readsWithoutRequest() {
        var machine = Machine()
        _ = machine.keystroke(at: 0)
        _ = machine.tick(at: 1)
        #expect(machine.fieldRead(Self.field(), token: 99, at: 1.1).isEmpty)
        #expect(machine.fieldRead(nil, token: 1, at: 1.1).isEmpty)
        _ = machine.keystroke(at: 2)
        _ = machine.tick(at: 3)
        let electron = FieldSnapshot(bundleID: "com.tinyspeck.slackmacgap", fieldID: 1, text: Self.typed, cursorUTF16: 0)
        #expect(machine.fieldRead(electron, token: 2, at: 3.1).isEmpty)
    }

    /// Slack et WhatsApp, 2026-12-14 : illisibles à la première pause, plus rien n'était lu avant la frappe suivante.
    @Test("A field that cannot be read yet is read again twice, then left alone until the next key")
    func readsAgain() {
        var machine = Machine()
        _ = machine.keystroke(at: 0)
        #expect(machine.tick(at: 1) == [.readField(token: 1)])
        _ = machine.fieldRead(nil, token: 1, at: 1.1)
        #expect(machine.tick(at: 1.5).isEmpty)
        #expect(machine.tick(at: 2.2) == [.readField(token: 2)])
        _ = machine.fieldRead(nil, token: 2, at: 2.3)
        #expect(machine.tick(at: 3.5).isEmpty)
        #expect(machine.tick(at: 5.4) == [.readField(token: 3)])
        _ = machine.fieldRead(nil, token: 3, at: 5.5)
        #expect(machine.tick(at: 60).isEmpty)
        #expect(!machine.needsTick)
    }

    @Test("Readable at the second read: the line is sent; another app meanwhile: nothing is read again")
    func readableLater() {
        var machine = Machine()
        _ = machine.keystroke(at: 0)
        _ = machine.tick(at: 1)
        _ = machine.fieldRead(nil, token: 1, at: 1.1)
        _ = machine.tick(at: 2.2)
        #expect(machine.fieldRead(Self.field(), token: 2, at: 2.3).count == 1)

        var left = Machine()
        _ = left.keystroke(at: 0)
        _ = left.tick(at: 1)
        _ = left.fieldRead(nil, token: 1, at: 1.1)
        _ = left.focusChanged()
        #expect(left.tick(at: 10).isEmpty)
    }

    @Test("Why a read asked nothing is known")
    func silence() {
        var machine = Machine()
        _ = machine.suspend()
        machine.dictated(Self.typed)
        _ = machine.resume(at: 0)
        for (index, (text, reason)) in [(Self.typed, Machine.Silence.dictated), ("ça va", .noLine)].enumerated() {
            let time = Double(index * 10 + 1)
            _ = machine.keystroke(at: time)
            _ = machine.tick(at: time + 1)
            _ = machine.fieldRead(Self.field(text), token: UInt64(index + 1), at: time + 1.1)
            #expect(machine.silence == reason)
        }
    }

    /// Vu en direct dans Gmail (2026-12-13) : une pause au sixième mot, deux mots de plus, et la phrase n'était jamais
    /// corrigée.
    @Test("A pause in the middle of a sentence: its last words are asked too, whatever the first request became",
          arguments: ["cancelled", "timed out", "failed", "clean", "shown"])
    func endOfSentenceIsAsked(firstRequest: String) {
        var machine = Machine()
        let start = "je pense que les envoi sont"
        let token = Self.requesting(&machine, field: Self.field(start))
        switch firstRequest {
        case "timed out": _ = machine.tick(at: 6.2)
        case "failed": _ = machine.requestFailed(token: token)
        case "clean": _ = machine.replyArrived(token: token, reply: CorrectionReply(shouldCorrect: false, corrected: ""), at: 2)
        case "shown": _ = machine.replyArrived(token: token, reply: CorrectionReply(
            shouldCorrect: true, corrected: "je pense que les envois sont"), at: 2)
        default: break
        }
        _ = machine.keystroke(at: 7)
        guard case .readField(let next) = machine.tick(at: 8).first else { Issue.record("no read"); return }
        #expect(machine.fieldRead(Self.field(start + " parti hier"), token: next, at: 8.1).count == 1)
    }

    @Test("A line already answered is not asked again as it is, nor for a space typed after it")
    func sameLine() {
        var machine = Machine()
        let token = Self.requesting(&machine)
        _ = machine.replyArrived(token: token, reply: CorrectionReply(shouldCorrect: false, corrected: ""), at: 2)
        for (index, text) in [Self.typed, Self.typed + " "].enumerated() {
            let time = Double(3 + 2 * index)
            _ = machine.keystroke(at: time)
            guard case .readField(let next) = machine.tick(at: time + 1).first else { Issue.record("no read"); return }
            #expect(machine.fieldRead(Self.field(text), token: next, at: time + 1.1).isEmpty)
        }
    }

    @Test("A line whose last word was held back is asked again once a space ends that word, not before")
    func heldLastWord() {
        var machine = Machine()
        let token = Self.requesting(&machine)
        _ = machine.replyArrived(token: token, reply: CorrectionReply(shouldCorrect: false, corrected: "", holdsLastWord: true), at: 2)
        for (index, (text, asked)) in [(Self.typed, false), (Self.typed + " ", true)].enumerated() {
            let time = Double(3 + 2 * index)
            _ = machine.keystroke(at: time)
            guard case .readField(let next) = machine.tick(at: time + 1).first else { Issue.record("no read"); return }
            #expect(machine.fieldRead(Self.field(text), token: next, at: time + 1.1).isEmpty != asked)
        }
    }

    /// Relecture du 2026-12-13 : « j'ai » accepté, la ligne passait pour lue en entier et « voiture » restait.
    @Test("The last word held back is asked again after another mistake of the line was corrected, or set aside", arguments: [true, false])
    func heldLastWordAfterAnotherMistake(accepted: Bool) {
        var machine = Machine()
        let corrected = Self.typed.replacingOccurrences(of: Self.typed.prefix { $0 != " " }, with: "Autre")
        let token = Self.requesting(&machine)
        _ = machine.replyArrived(token: token, reply: CorrectionReply(shouldCorrect: true, corrected: corrected, holdsLastWord: true), at: 2)
        if accepted {
            _ = machine.shown(token: token, at: 2.1, asCard: true)
            _ = machine.acceptGesture(swallowedAt: 2.2)
            _ = machine.applyFinished(token: token, outcome: .applied, at: 2.3)
        } else {
            _ = machine.setAside()
        }
        let line = accepted ? corrected : Self.typed
        for (index, (text, asked)) in [(line, false), (line + " ", true)].enumerated() {
            let time = Double(4 + 2 * index)
            _ = machine.keystroke(at: time)
            guard case .readField(let next) = machine.tick(at: time + 1).first else { Issue.record("no read"); return }
            #expect(machine.fieldRead(Self.field(text), token: next, at: time + 1.1).isEmpty != asked)
        }
    }

    @Test("requesting × keystroke → cancelRequest, typing again")
    func keystrokeCancels() {
        var machine = Machine()
        let token = Self.requesting(&machine)
        #expect(machine.keystroke(at: 1.5) == [.cancelRequest(token: token)])
        #expect(machine.state == .typing)
    }

    @Test("The correction key may serve a selected text while nothing is asked, shown or paused")
    func freeForASelection() {
        var machine = Machine()
        #expect(machine.isFree)
        _ = machine.keystroke(at: 0)
        #expect(machine.isFree)
        let token = Self.requesting(&machine)
        #expect(!machine.isFree)
        _ = machine.requestFailed(token: token)
        #expect(machine.isFree)
        _ = machine.suspend()
        #expect(!machine.isFree)
    }

    @Test("requesting × tick past the timeout → cancelRequest")
    func requestTimeout() {
        var machine = Machine()
        let token = Self.requesting(&machine)
        #expect(machine.tick(at: 6.2) == [.cancelRequest(token: token)])
        #expect(machine.state == .idle)
    }

    // MARK: réponse

    @Test("requesting × reply with a correction → show and arm")
    func showsSuggestion() {
        var machine = Machine()
        let token = Self.requesting(&machine)
        let actions = machine.replyArrived(token: token, reply: CorrectionReply(shouldCorrect: true, corrected: Self.fixed), at: 2)
        guard case .show(let suggestion) = actions.first else { Issue.record("not shown"); return }
        #expect(suggestion.corrected == Self.fixed)
        #expect(actions.last == .arm(untilSeconds: 2.5))
    }

    @Test("Reply for an old token is dropped")
    func oldReply() {
        var machine = Machine()
        let token = Self.requesting(&machine)
        _ = machine.keystroke(at: 1.5)
        #expect(machine.replyArrived(token: token, reply: CorrectionReply(shouldCorrect: true, corrected: Self.fixed), at: 2).isEmpty)
    }

    @Test("Clean, empty or rewritten reply → nothing shown, and the paragraph is not asked again")
    func nothingToShow() {
        var machine = Machine()
        var token = Self.requesting(&machine)
        let rewrite = "Je travaille actuellement sur notre projet commun, tout avance."
        #expect(machine.replyArrived(token: token, reply: CorrectionReply(shouldCorrect: true, corrected: rewrite), at: 2).isEmpty)
        _ = machine.keystroke(at: 3)
        _ = machine.tick(at: 4)
        token += 1
        // Même texte dans un autre champ : déjà traité, pas redemandé.
        #expect(machine.fieldRead(Self.field(fieldID: 8), token: token, at: 4.1).isEmpty)
    }

    @Test("requestFailed → idle, nothing shown")
    func failure() {
        var machine = Machine()
        let token = Self.requesting(&machine)
        #expect(machine.requestFailed(token: token).isEmpty)
        #expect(machine.state == .idle)
    }

    // MARK: suggestion affichée

    @Test("showing × tick → the lease is renewed; after 15 s the card, which covers the text, hides without a refusal")
    func lease() {
        var machine = Machine()
        _ = Self.showing(&machine)
        #expect(machine.tick(at: 3) == [.arm(untilSeconds: 3.5)])
        #expect(machine.tick(at: 17) == [.hide, .disarm])
    }

    @Test("showing × keystroke → hide and disarm; the line is asked again at the next pause")
    func keystrokeHides() {
        var machine = Machine()
        let token = Self.showing(&machine)
        #expect(machine.keystroke(at: 3) == [.hide, .disarm])
        _ = machine.tick(at: 4)
        #expect(machine.fieldRead(Self.field(Self.typed + " "), token: token + 1, at: 4.1).count == 1)
    }

    @Test("showing × Esc or focus change → hide and disarm")
    func dismiss() {
        var machine = Machine()
        _ = Self.showing(&machine)
        #expect(Self.hidesAndIgnores(machine.dismissGesture()))
        var other = Machine()
        _ = Self.showing(&other)
        #expect(other.focusChanged() == [.hide, .disarm])
    }

    @Test("A dismissed paragraph is not asked again until its text changes")
    func dismissedUntilChanged() {
        var machine = Machine()
        let token = Self.showing(&machine)
        _ = machine.dismissGesture()
        _ = machine.keystroke(at: 3)
        _ = machine.tick(at: 4)
        #expect(machine.fieldRead(Self.field(), token: token + 1, at: 4.1).isEmpty)
        _ = machine.keystroke(at: 5)
        _ = machine.tick(at: 6)
        let changed = Self.typed + " Et voilà."
        let actions = machine.fieldRead(Self.field(changed), token: token + 2, at: 6.1)
        #expect(actions == [.request(token: token + 2, block: TextBlock(text: changed, utf16Range: 1_008..<(1_008 + changed.utf16.count)))])
    }

    /// La ligne continue d'un mot : elle est redemandée, et le modèle refait les mêmes corrections.
    private static func askedAgain(_ machine: inout Machine, _ added: String, corrected: String) -> [Machine.Action] {
        _ = machine.keystroke(at: 10)
        guard case .readField(let token) = machine.tick(at: 11).first else { Issue.record("no read"); return [] }
        #expect(machine.fieldRead(field(typed + added), token: token, at: 11.1).count == 1)
        return machine.replyArrived(token: token, reply: CorrectionReply(shouldCorrect: true, corrected: corrected), at: 12)
    }

    /// Relecture du 2026-12-13 : un mot plus loin, la correction revenait ; un second Échap la faisait taire partout.
    @Test("A change refused with Esc, or given back with ⌘Z, does not come back one word later", arguments: ["esc", "undo"])
    func refusedChange(how: String) {
        var machine = Machine()
        let token = Self.showing(&machine)
        if how == "esc" {
            _ = machine.escape(at: 3)
        } else {
            _ = machine.acceptGesture(swallowedAt: 3)
            _ = machine.applyFinished(token: token, outcome: .applied, at: 3)
            _ = machine.undo(at: 4)
        }
        var other = machine
        #expect(Self.askedAgain(&machine, " Demain", corrected: Self.fixed + " Demain").isEmpty)
        // Une faute nouvelle est proposée, seule.
        let actions = Self.askedAgain(&other, " Demin", corrected: Self.fixed + " Demain")
        guard case .show(let suggestion) = actions.first else { Issue.record("nothing shown"); return }
        #expect(suggestion.corrected == Self.typed + " Demain")
    }

    @Test("A line set aside (never placed, or a word kept as it is) refuses nothing")
    func setAside() {
        var machine = Machine()
        _ = Self.showing(&machine)
        #expect(machine.setAside() == [.hide, .disarm])
        #expect(Self.askedAgain(&machine, " Demain", corrected: Self.fixed + " Demain").first != nil)
    }

    // MARK: acceptation

    @Test("showing × accept → disarm, hide, apply the covering edit shifted into the field")
    func accept() {
        var machine = Machine()
        let token = Self.showing(&machine)
        let actions = machine.acceptGesture(swallowedAt: 3)
        // « la je suis en train de bossé » (8..<36 dans le paragraphe, qui commence à 1 008).
        let edit = TextEdit(utf16Range: 1_016..<1_044, replacement: "là je suis en train de bosser")
        let cursor = 1_059 + 1 // fin de paragraphe, décalée d'un caractère (« bosser » au lieu de « bossé »)
        #expect(actions == [.disarm, .hide, .apply(token: token, edit: edit, expected: TextBlock(text: Self.typed, utf16Range: 1_008..<1_059), cursorAfter: cursor)])
    }

    @Test("Tab with nothing shown, but a letter already seen after it → the Tab is dropped, not replayed after the letter")
    func acceptNothingAfterLetter() {
        var machine = Machine()
        _ = machine.keystroke(at: 5.05)
        #expect(machine.acceptGesture(swallowedAt: 5.0).isEmpty)
        // Une lettre tapée avant le Tab : il est rendu.
        var other = Machine()
        _ = other.keystroke(at: 4.9)
        #expect(other.acceptGesture(swallowedAt: 5.0) == [.replayAcceptKey])
    }

    @Test("Accept with nothing shown: a swallowed Tab is given back, the passive gesture does nothing")
    func acceptNothing() {
        var machine = Machine()
        #expect(machine.acceptGesture(swallowedAt: 1) == [.replayAcceptKey])
        #expect(machine.acceptGesture(swallowedAt: nil).isEmpty)
    }

    @Test("applying × applied → idle, the corrected paragraph is not asked again")
    func applied() {
        var machine = Machine()
        let token = Self.showing(&machine)
        _ = machine.acceptGesture(swallowedAt: 3)
        #expect(machine.applyFinished(token: token, outcome: .applied, at: 3).isEmpty)
        #expect(machine.state == .idle)
    }

    @Test("applying × stale → the swallowed Tab is replayed; with the passive gesture, nothing")
    func stale() {
        var machine = Machine()
        let token = Self.showing(&machine)
        _ = machine.acceptGesture(swallowedAt: 3)
        #expect(machine.applyFinished(token: token, outcome: .stale, at: 3) == [.replayAcceptKey])
        var passive = Machine()
        let passiveToken = Self.showing(&passive)
        _ = passive.acceptGesture(swallowedAt: nil)
        #expect(passive.applyFinished(token: passiveToken, outcome: .stale, at: 3).isEmpty)
    }

    @Test("applying × refused → copy the correction to the clipboard, replay the Tab")
    func refused() {
        var machine = Machine()
        let token = Self.showing(&machine)
        _ = machine.acceptGesture(swallowedAt: 3)
        #expect(machine.applyFinished(token: token, outcome: .refused, at: 3) == [.copyFallback(Self.fixed)])
    }

    @Test("Tab then a letter within 100 ms → the paste is cancelled, the Tab is dropped")
    func tabThenLetter() {
        var machine = Machine()
        let token = Self.showing(&machine)
        _ = machine.acceptGesture(swallowedAt: 3.00)
        #expect(machine.keystroke(at: 3.05) == [.cancelApply(token: token)])
        #expect(machine.applyFinished(token: token, outcome: .cancelled, at: 3).isEmpty) // déjà sorti
    }

    @Test("A letter typed just before the Tab, seen late → cancel, and the Tab is replayed after it")
    func letterThenTab() {
        var machine = Machine()
        let token = Self.showing(&machine)
        _ = machine.acceptGesture(swallowedAt: 3.05)
        #expect(machine.keystroke(at: 3.00) == [.cancelApply(token: token), .replayAcceptKey])
    }

    @Test("A keystroke right after an applied accept is ordinary typing")
    func keystrokeAfterAccept() {
        var machine = Machine()
        let token = Self.showing(&machine)
        _ = machine.acceptGesture(swallowedAt: 3)
        _ = machine.applyFinished(token: token, outcome: .applied, at: 3)
        #expect(machine.keystroke(at: 3.2).isEmpty)
        #expect(machine.state == .typing)
    }

    /// ⌘Z vu juste après une acceptation par Tab : l'app rend le texte ; la machine demande de remettre le curseur
    /// d'avant si l'app laisse le texte rendu sélectionné.
    static let acceptedEdit = TextEdit(utf16Range: 1_016..<1_044, replacement: "là je suis en train de bosser")
    static let acceptedBlock = TextBlock(text: typed, utf16Range: 1_008..<1_059)

    @Test("Accepted × ⌘Z within the window → caret restore asked, with the original span and the cursor from before")
    func undoAfterAccept() {
        var machine = Machine()
        let token = Self.showing(&machine)
        _ = machine.acceptGesture(swallowedAt: 3)
        _ = machine.applyFinished(token: token, outcome: .applied, at: 3)
        let actions = machine.undo(at: 4)
        #expect(actions == [.restoreCaretAfterUndo(token: token, edit: Self.acceptedEdit, expected: Self.acceptedBlock,
                                                   cursorBefore: 1_059)])
        // Pas d'apprentissage ; annuler n'est pas taper : rien n'est relu avant la prochaine frappe.
        #expect(machine.state == .idle)
        #expect(machine.undo(at: 4.5).isEmpty)
    }

    @Test("Accepted × ⌘Z, then a key typed and erased: the line given back is not asked again")
    func undoneAcceptNotAskedAgain() {
        var machine = Machine()
        let token = Self.showing(&machine)
        _ = machine.acceptGesture(swallowedAt: 3)
        _ = machine.applyFinished(token: token, outcome: .applied, at: 3)
        _ = machine.undo(at: 4)
        #expect(machine.tick(at: 5).isEmpty)
        _ = machine.keystroke(at: 6)
        guard case .readField(let read) = machine.tick(at: 7).first else { Issue.record("no read"); return }
        #expect(machine.fieldRead(Self.field(), token: read, at: 7.1).isEmpty)
    }

    @Test("⌘Z after another key, after the window, in another field or after a failed accept → nothing to restore")
    func undoAfterAcceptOutsideWindow() {
        func accepted(_ outcome: Machine.ApplyOutcome = .applied) -> Machine {
            var machine = Machine()
            let token = Self.showing(&machine)
            _ = machine.acceptGesture(swallowedAt: 3)
            _ = machine.applyFinished(token: token, outcome: outcome, at: 3)
            return machine
        }
        var typed = accepted()
        _ = typed.keystroke(at: 3.5)
        #expect(typed.undo(at: 4).isEmpty)
        var late = accepted()
        #expect(late.undo(at: 33.1).isEmpty)
        var moved = accepted()
        _ = moved.focusChanged()
        #expect(moved.undo(at: 4).isEmpty)
        var stale = accepted(.stale)
        #expect(stale.undo(at: 4).isEmpty)
    }

    @Test("Cursor after the edit: shifted when after, end of replacement when inside, unchanged before")
    func cursorAfter() {
        let edit = TextEdit(utf16Range: 10..<15, replacement: "abcdefg")
        #expect(Machine.cursor(20, after: edit) == 22)
        #expect(Machine.cursor(12, after: edit) == 17)
        #expect(Machine.cursor(4, after: edit) == 4)
    }

    // MARK: dictée

    @Test("Dictation in the middle of a request → cancelled, then nothing happens until resume")
    func suspendDuringRequest() {
        var machine = Machine()
        let token = Self.requesting(&machine)
        #expect(machine.suspend() == [.cancelRequest(token: token)])
        #expect(machine.keystroke(at: 2).isEmpty)
        #expect(!machine.needsTick)
    }

    @Test("Suspend while a suggestion shows → hidden and disarmed")
    func suspendWhileShowing() {
        var machine = Machine()
        _ = Self.showing(&machine)
        #expect(machine.suspend() == [.hide, .disarm])
    }

    @Test("After resume, a dictation alone never triggers a request")
    func resumeBaseline() {
        var machine = Machine()
        _ = machine.suspend()
        machine.dictated(Self.typed)
        _ = machine.resume(at: 10)
        _ = machine.keystroke(at: 11)
        _ = machine.tick(at: 12)
        #expect(machine.fieldRead(Self.field(), token: 1, at: 12.1).isEmpty)
        _ = machine.keystroke(at: 13)
        _ = machine.tick(at: 14)
        #expect(machine.fieldRead(Self.field(Self.typed + " Et trois mots"), token: 2, at: 14.1).count == 1)
    }
}
