import AppKit
import os
import SouffleCore

/// La touche de correction sur un texte sélectionné : le lire, demander sa correction, la montrer, puis la coller ligne par
/// ligne quand on appuie encore. Toute autre touche, un clic ou un changement d'app arrête tout (`cancel`).
@MainActor
final class SelectionCorrector {
    private enum State {
        case idle
        case reading
        case asking(Task<Void, Never>)
        case showing(SelectionCorrection, in: SelectedText)
        /// Lu par `CorrectionInserter` juste avant chaque Cmd+V.
        case applying(cancelled: OSAllocatedUnfairLock<Bool>)

        var isBusy: Bool {
            switch self {
            case .idle, .reading: false
            case .asking, .showing, .applying: true
            }
        }
    }

    static let workingNotice = "Souffle relit votre sélection…"
    static let cleanNotice = "Rien à corriger."
    static let tooLongNotice = "Sélection trop longue\u{00A0}: 2\u{202F}000 caractères au plus."
    static let unreadableNotice = "Souffle n’a pas su corriger ce texte. Réessayez."
    static let copiedNotice = "Texte corrigé copié. Sélectionnez l’ancien, puis ⌘V."
    private static let noticeDuration: Duration = .seconds(2)
    private static let longNoticeDuration: Duration = .seconds(4)

    /// Les mêmes que pour la correction en direct : une app « Jamais » n'est jamais lue.
    private let rules: () -> LiveCorrectionAppRules
    /// Les mots à laisser tels quels.
    private let filter: (CorrectionReply, TextBlock) -> CorrectionReply
    /// La correction en direct attend tant qu'un texte sélectionné se corrige ; pas pendant la lecture, où l'on ne sait
    /// pas encore si quelque chose est sélectionné.
    private let onBusyChanged: (Bool) -> Void
    private let panel = SuggestionPanel()
    /// Change à chaque début et à chaque arrêt : une réponse d'avant ne fait plus rien.
    private var turn = 0
    private var state = State.idle {
        didSet {
            if oldValue.isBusy != state.isBusy { onBusyChanged(state.isBusy) }
        }
    }

    init(rules: @escaping () -> LiveCorrectionAppRules, filter: @escaping (CorrectionReply, TextBlock) -> CorrectionReply,
         onBusyChanged: @escaping (Bool) -> Void) {
        self.rules = rules
        self.filter = filter
        self.onBusyChanged = onBusyChanged
    }

    var isBusy: Bool { state.isBusy }

    /// `otherwise` : rien n'est sélectionné, la touche garde son rôle de toujours.
    func keyPressed(otherwise: @escaping () -> Void) {
        switch state {
        case .idle: read(otherwise: otherwise)
        case .showing(let correction, let selected): apply(correction, in: selected)
        case .reading, .asking, .applying: break
        }
    }

    /// Pendant un collage, il finit sa ligne et n'en commence pas d'autre.
    func cancel() {
        switch state {
        case .idle: return
        case .applying(let cancelled): cancelled.withLock { $0 = true }
        case .asking(let task):
            task.cancel()
            stop()
        case .reading, .showing: stop()
        }
    }

    private func stop() {
        turn += 1
        state = .idle
        panel.hide()
    }

    // MARK: - Lire et demander

    private func read(otherwise: @escaping () -> Void) {
        turn += 1
        let turn = turn
        state = .reading
        Task { [weak self] in
            guard let self else { return }
            // Même tour du thread principal que la lecture : l'app au premier plan est permise.
            let isAllowed = rules().isEnabled(bundleID: NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
            let selected = isAllowed ? await FocusedTextReader.readSelection() : nil
            guard self.turn == turn else { return }
            guard let selected, rules().isEnabled(bundleID: selected.bundleID) else {
                state = .idle
                otherwise()
                return
            }
            switch selected.reading {
            case .tooLong: finish(Self.tooLongNotice, for: Self.longNoticeDuration, near: selected)
            case .nothing: finish(Self.cleanNotice, near: selected)
            case .lines(let lines): ask(lines, in: selected, turn: turn)
            }
        }
    }

    private func ask(_ lines: SelectionLines, in selected: SelectedText, turn: Int) {
        let style = AppStyle.forApp(bundleID: selected.bundleID)
        let extras = Preferences.correctionExtras
        let instructions = Preferences.correctionInstructions.trimmingCharacters(in: .whitespacesAndNewlines)
        let corrector = LiveCorrector(client: AnthropicClient(access: Credentials.access))
        let startedAt = ProcessInfo.processInfo.systemUptime
        present(.notice(Self.workingNotice), near: selected)
        state = .asking(Task { [weak self] in
            let result: Result<CorrectionReply?, AnthropicError>
            do throws(AnthropicError) {
                result = .success(try await corrector.correct(lines, style: style, extras: extras, instructions: instructions))
            } catch {
                result = .failure(error)
            }
            guard let self, self.turn == turn else { return }
            switch result {
            case .failure(let error):
                log("error", lines, selected, startedAt)
                finish(FormattingError.anthropic(error).errorDescription ?? Self.unreadableNotice, for: Self.longNoticeDuration,
                       near: selected)
            case .success(let reply):
                let outcome = lines.outcome(of: reply, style: style, extras: extras, rewrites: !instructions.isEmpty, filter: filter)
                show(outcome, lines, in: selected, startedAt: startedAt)
            }
        })
    }

    private func show(_ outcome: SelectionLines.Outcome, _ lines: SelectionLines, in selected: SelectedText, startedAt: Double) {
        switch outcome {
        case .unreadable:
            log("unreadable", lines, selected, startedAt)
            finish(Self.unreadableNotice, for: Self.longNoticeDuration, near: selected)
        case .clean:
            log("clean", lines, selected, startedAt)
            finish(Self.cleanNotice, near: selected)
        case .corrected(let correction):
            log("shown", lines, selected, startedAt)
            state = .showing(correction, in: selected)
            // Jamais Tab : sur un texte sélectionné, il le remplacerait.
            present(.selection(correction, hint: .gesture(Preferences.correctionGesture)), near: selected)
        }
    }

    // MARK: - Appliquer

    private func apply(_ correction: SelectionCorrection, in selected: SelectedText) {
        let cancelled = OSAllocatedUnfairLock(initialState: false)
        state = .applying(cancelled: cancelled)
        panel.hide()
        Task { [weak self] in
            guard let self else { return }
            let outcome = await paste(correction.steps, in: selected, cancelled: cancelled)
            Log.liveCorrection.info("""
            correction selection accept app=\(selected.bundleID ?? "unknown", privacy: .public) \
            lines=\(correction.steps.count, privacy: .public) outcome=\("\(outcome)", privacy: .public)
            """)
            switch outcome {
            case .applied, .cancelled, .cancelledWithoutTab: stop()
            // L'app ne laisse pas remplacer, ou son champ ne se relit plus : tout le texte corrigé, à coller soi-même.
            case .refused, .stale: copy(correction.corrected, near: selected)
            }
        }
    }

    private func paste(_ steps: [SelectionCorrection.Step], in selected: SelectedText,
                       cancelled: OSAllocatedUnfairLock<Bool>) async -> LiveCorrectionMachine.ApplyOutcome {
        guard !steps.isEmpty else { return .refused }
        for step in steps {
            let frontmost = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
            guard !cancelled.withLock({ $0 }),
                  rules().allowsAccept(frontmostBundleID: frontmost, suggestionBundleID: selected.bundleID) else { return .cancelled }
            let outcome = await CorrectionInserter.apply(step.edit, expected: step.expected, cursorAfter: step.cursorAfter,
                                                         isCancelled: { cancelled.withLock { $0 } })
            guard outcome == .applied else { return outcome }
        }
        return .applied
    }

    private func copy(_ corrected: String, near selected: SelectedText) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(corrected, forType: .string)
        finish(Self.copiedNotice, for: Self.longNoticeDuration, near: selected)
    }

    // MARK: - Dire

    private func finish(_ message: String, for duration: Duration = noticeDuration, near selected: SelectedText) {
        turn += 1
        state = .idle
        panel.flash(message, at: origin(of: .notice(message), near: selected), for: duration)
    }

    private func present(_ content: SuggestionView.Content, near selected: SelectedText) {
        panel.present(content, at: origin(of: content, near: selected))
    }

    private func origin(of content: SuggestionView.Content, near selected: SelectedText) -> CGPoint {
        panel.origin(for: content, near: selected.selectionRect, element: selected.elementFrame)
    }

    /// Comptes, durée, issue et identifiant de l'app : jamais de texte.
    private func log(_ outcome: String, _ lines: SelectionLines, _ selected: SelectedText, _ startedAt: Double) {
        let ms = Int((ProcessInfo.processInfo.systemUptime - startedAt) * 1000)
        Log.liveCorrection.notice("""
        correction selection app=\(selected.bundleID ?? "unknown", privacy: .public) ms=\(ms, privacy: .public) \
        length=\(lines.request.utf16.count, privacy: .public) outcome=\(outcome, privacy: .public)
        """)
    }
}
