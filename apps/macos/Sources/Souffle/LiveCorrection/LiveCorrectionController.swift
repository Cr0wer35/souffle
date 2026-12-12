import AppKit
import os
import SouffleCore

/// Fait tourner la correction en direct : donne à `LiveCorrectionMachine` la frappe, le focus, la dictée et le temps,
/// et exécute ce qu'elle demande (lire le champ, demander une correction, montrer ou cacher la suggestion).
/// N'existe que si `liveCorrectionEnabled` est vrai.
///
/// Phase 2 : la suggestion se montre, rien ne s'applique. Le tap n'est jamais armé d'ici.
@MainActor
final class LiveCorrectionController {
    /// Ce que montre la barre des menus après plusieurs échecs de suite.
    enum Status {
        case keyRefused
        case offline

        var menuTitle: String {
            switch self {
            case .keyRefused: "Correction en direct\u{00A0}: clé refusée"
            case .offline: "Correction en direct\u{00A0}: hors ligne"
            }
        }
    }

    private typealias Action = LiveCorrectionMachine.Action

    private static let tickInterval: TimeInterval = 0.1
    private static let failuresBeforeStatus = 3

    /// Une demande de correction en cours, de quoi l'annuler et la journaliser.
    private struct Request {
        let token: UInt64
        let block: TextBlock
        let bundleID: String?
        let startedAt: Double
        let task: Task<Void, Never>
    }

    /// Où était le curseur à la lecture qui a produit la demande : là où poser la suggestion.
    private struct Anchor {
        let token: UInt64
        let caret: CGRect?
        let element: CGRect?
        let bundleID: String?
    }

    /// Appelé quand l'état à montrer dans la barre des menus change (nil : rien à signaler).
    var onStatusChanged: (Status?) -> Void = { _ in }
    var acceptHint: SuggestionView.AcceptHint {
        get { panel.acceptHint }
        set { panel.acceptHint = newValue }
    }

    private var machine = LiveCorrectionMachine()
    private let rules: LiveCorrectionAppRules
    private let panel = SuggestionPanel()
    private var tickTimer: Timer?
    private var activationObserver: NSObjectProtocol?
    private var request: Request?
    private var anchor: Anchor?
    private var failuresInARow = 0

    init(rules: LiveCorrectionAppRules = LiveCorrectionAppRules()) {
        self.rules = rules
    }

    func start() {
        guard activationObserver == nil else { return }
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.focusMoved() }
        }
    }

    /// Tout s'arrête : plus de demande, plus de suggestion, plus de minuterie (la machine suspendue n'en veut plus).
    func stop() {
        if let activationObserver { NSWorkspace.shared.notificationCenter.removeObserver(activationObserver) }
        activationObserver = nil
        execute(machine.suspend())
    }

    // MARK: - Événements

    /// Instants en secondes depuis le démarrage (`NSEvent.timestamp`).
    func keystroke(at time: Double) {
        execute(machine.keystroke(at: time))
    }

    func dismiss() {
        execute(machine.dismissGesture())
    }

    func focusMoved() {
        execute(machine.focusChanged())
    }

    /// Pendant une dictée, rien n'est lu ni envoyé ; après, le texte dicté sert de point de départ et ne part jamais.
    func dictationActiveChanged(_ isActive: Bool) {
        execute(isActive ? machine.suspend() : machine.resume(at: Self.now))
    }

    private func tick() {
        execute(machine.tick(at: Self.now), cancelOutcome: "timeout")
    }

    /// Même horloge que `NSEvent.timestamp`.
    private static var now: Double {
        ProcessInfo.processInfo.systemUptime
    }

    // MARK: - Actions

    /// `cancelOutcome` : ce que journalise une demande annulée (par le temps, ou par l'utilisateur).
    private func execute(_ actions: [Action], cancelOutcome: String = "stale") {
        for action in actions {
            switch action {
            case .readField(let token): readField(token: token)
            case .request(let token, let block): startRequest(token: token, block: block)
            case .cancelRequest(let token): cancelRequest(token: token, outcome: cancelOutcome)
            case .show(let suggestion): show(suggestion)
            case .hide: panel.hide()
            // Phase 3 : l'acceptation n'existe pas encore. Armer le tap avalerait un Tab que rien n'applique.
            case .arm, .disarm, .apply, .cancelApply, .copyFallback, .replayAcceptKey: break
            }
        }
        updateTicking()
    }

    /// La minuterie ne tourne que si le temps fait évoluer la machine.
    private func updateTicking() {
        if machine.needsTick, tickTimer == nil {
            tickTimer = Timer.scheduledTimer(withTimeInterval: Self.tickInterval, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick() }
            }
        } else if !machine.needsTick, let timer = tickTimer {
            timer.invalidate()
            tickTimer = nil
        }
    }

    /// Les règles par app passent avant toute lecture : une app exclue n'est jamais lue.
    /// Vérifiées dans la tâche, juste avant la lecture : `readField` prend l'app au premier plan dans le même tour
    /// du thread principal, sans laisser une activation (un gestionnaire de mots de passe) se glisser entre les deux.
    private func readField(token: UInt64) {
        Task { [weak self] in
            guard let self else { return }
            guard rules.isEnabled(bundleID: NSWorkspace.shared.frontmostApplication?.bundleIdentifier) else {
                fieldArrived(nil, token: token)
                return
            }
            fieldArrived(await FocusedTextReader.readField(), token: token)
        }
    }

    private func fieldArrived(_ field: CorrectionField?, token: UInt64) {
        // L'app au premier plan a pu changer pendant la lecture : la règle est revérifiée sur celle du champ lu.
        let field = field.flatMap { rules.isEnabled(bundleID: $0.snapshot.bundleID) ? $0 : nil }
        if let field {
            anchor = Anchor(token: token, caret: field.caretRect, element: field.elementFrame,
                            bundleID: field.snapshot.bundleID)
        }
        execute(machine.fieldRead(field?.snapshot, token: token, at: Self.now))
    }

    private func startRequest(token: UInt64, block: TextBlock) {
        request?.task.cancel()
        let corrector = LiveCorrector(client: AnthropicClient(apiKey: Credentials.get(.anthropic) ?? ""))
        let task = Task { [weak self] in
            let result: Result<CorrectionReply?, AnthropicError>
            do throws(AnthropicError) {
                result = .success(try await corrector.correct(block))
            } catch {
                result = .failure(error)
            }
            guard !Task.isCancelled else { return }
            self?.requestFinished(token: token, result: result)
        }
        let bundleID = anchor?.token == token ? anchor?.bundleID : nil
        request = Request(token: token, block: block, bundleID: bundleID, startedAt: Self.now, task: task)
    }

    private func cancelRequest(token: UInt64, outcome: String) {
        guard let request, request.token == token else { return }
        request.task.cancel()
        self.request = nil
        log(request, outcome: outcome)
    }

    private func requestFinished(token: UInt64, result: Result<CorrectionReply?, AnthropicError>) {
        guard let request, request.token == token else { return }
        self.request = nil
        switch result {
        case .success(let reply):
            recordSuccess()
            let actions = machine.replyArrived(token: token, reply: reply, at: Self.now)
            log(request, outcome: Self.outcome(of: reply, for: request.block, actions: actions))
            execute(actions)
        case .failure(let error):
            if case .timeout = error {
                log(request, outcome: "timeout")
            } else {
                log(request, outcome: "error")
            }
            recordFailure(error)
            execute(machine.requestFailed(token: token))
        }
    }

    /// La machine ne dit pas pourquoi elle ne montre rien : sans suggestion, une réponse illisible est une erreur,
    /// une réponse sans changement est propre, et le reste a été écarté comme réécriture.
    private static func outcome(of reply: CorrectionReply?, for block: TextBlock, actions: [Action]) -> String {
        if actions.contains(where: { if case .show = $0 { true } else { false } }) { return "shown" }
        guard let reply else { return "error" }
        if !reply.shouldCorrect || CorrectionDiff(original: block.text, corrected: reply.corrected).isEmpty {
            return "clean"
        }
        return "rewrite"
    }

    private func show(_ suggestion: LiveCorrectionMachine.Suggestion) {
        let anchor = self.anchor?.token == suggestion.token ? self.anchor : nil
        let screens = NSScreen.screens.map { GhostPlacement.ScreenFrame(frame: $0.frame, visibleFrame: $0.visibleFrame) }
        let origin = GhostPlacement.origin(panelSize: panel.size(for: suggestion), caret: anchor?.caret,
                                           element: anchor?.element, screens: screens)
        panel.show(suggestion, at: origin)
    }

    // MARK: - Échecs de suite

    private func recordSuccess() {
        if failuresInARow >= Self.failuresBeforeStatus { onStatusChanged(nil) }
        failuresInARow = 0
    }

    /// Seules la clé et le réseau se signalent : une surcharge ou une erreur du serveur passe d'elle-même.
    private func recordFailure(_ error: AnthropicError) {
        let status: Status
        switch error {
        case .missingAPIKey, .keyRejected, .noCredit: status = .keyRefused
        case .offline, .timeout: status = .offline
        case .overloaded, .server, .invalidRequest: return
        }
        failuresInARow += 1
        if failuresInARow >= Self.failuresBeforeStatus { onStatusChanged(status) }
    }

    /// Comptes, durée, issue et identifiant de l'app : jamais de texte.
    private func log(_ request: Request, outcome: String) {
        let ms = Int((Self.now - request.startedAt) * 1000)
        Log.liveCorrection.info("""
        correction request app=\(request.bundleID ?? "unknown", privacy: .public) ms=\(ms, privacy: .public) \
        words=\(request.block.wordCount, privacy: .public) outcome=\(outcome, privacy: .public)
        """)
    }
}
