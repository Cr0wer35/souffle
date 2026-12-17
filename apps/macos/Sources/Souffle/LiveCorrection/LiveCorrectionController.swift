import AppKit
import os
import SouffleCore

/// Fait tourner la correction en direct : donne à `LiveCorrectionMachine` la frappe, le focus, la dictée et le temps,
/// et exécute ce qu'elle demande : lire le champ, demander une correction, montrer ou cacher la suggestion (carte, ou
/// soulignements et carte au survol selon le mode), armer le tap de Tab pendant qu'elle est montrée, l'appliquer,
/// faire briller les mots corrigés, rendre un Tab avalé pour rien.
/// N'existe que si `liveCorrectionEnabled` est vrai.
@MainActor
final class LiveCorrectionController {
    /// Ce que montre la barre des menus après plusieurs échecs de suite.
    enum Status {
        case keyRefused
        case offline
        /// Le compte Souffle ne permet plus de corriger : session finie, semaine gratuite utilisée, limite du jour.
        case refused(SouffleAPIError)

        private static func title(_ reason: String) -> String {
            "Correction en direct\u{00A0}: \(reason.prefix(1).lowercased() + reason.dropFirst())"
        }

        var menuTitle: String {
            switch self {
            case .keyRefused: "Correction en direct\u{00A0}: clé refusée"
            case .offline: "Correction en direct\u{00A0}: hors ligne"
            case .refused(let error):
                Self.title(error == .signedOut ? SouffleServer.signInMessage : error.pillMessage)
            }
        }
    }

    /// Le geste qui a accepté : Tab avalé par le tap, ou la touche de correction.
    enum Gesture: Equatable {
        case tab
        case key(CorrectionGesture)
        /// Mode automatique : collé sans geste.
        case alone

        /// Pour le log : `tab`, `option`, `command`, `combination` ou `alone`.
        var logName: String {
            switch self {
            case .tab: "tab"
            case .alone: "alone"
            case .key(.rightOption): "option"
            case .key(.rightCommand): "command"
            case .key(.combination): "combination"
            }
        }
    }

    static let copiedNotice = "Copié — collez avec ⌘V"

    private typealias Action = LiveCorrectionMachine.Action

    private static let tickInterval: TimeInterval = 0.1
    /// Les soulignements restent tant que rien ne bouge : leur place et leur texte sont relus à ce rythme.
    private static let placementCheckInterval: Duration = .seconds(1)
    private static let failuresBeforeStatus = 3
    private static let noticeDuration: Duration = .seconds(2)
    private static let stepBackNoticeDuration: Duration = .seconds(4)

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
        /// Le champ lu : les soulignements ne se placent que dans celui-ci.
        let fieldID: Int?
    }

    /// Les mots soulignés de la suggestion montrée : de quoi poser la carte au survol.
    private struct Underlined {
        let spans: [CorrectionSpan]
        /// Coordonnées d'accessibilité, pour placer la carte comme près du curseur.
        let accessibilityRects: [CGRect?]
        /// Rectangles d'écran AppKit, pour la zone de survol.
        let screenRects: [CGRect?]
        /// Le mot dont la carte est montrée.
        var hovered: Int?
    }

    /// Un collage réussi, par son jeton : là où ⌘Z le rendra.
    private struct Pasted {
        let token: UInt64
        let bundleID: String?
        let fieldID: Int?
    }

    /// Une acceptation en cours d'application, de quoi l'annuler et la journaliser.
    private struct Accept {
        let token: UInt64
        let gesture: Gesture
        let bundleID: String?
        /// Le champ lu pour la suggestion : un ⌘Z ne remet le curseur que dans celui-ci.
        let fieldID: Int?
        let startedAt: Double
        /// Lu par `CorrectionInserter` juste avant Cmd+V.
        let cancelled = OSAllocatedUnfairLock(initialState: false)
        /// Le Tab à rendre attend la fin de l'application : rendu pendant, il remplacerait la plage sélectionnée ;
        /// après Cmd+V, il n'est plus rendu (`ApplyCancelRule.replaysSwallowedTab`).
        var replayPending = false
    }

    /// Appelé quand l'état à montrer dans la barre des menus change (nil : rien à signaler).
    var onStatusChanged: (Status?) -> Void = { _ in }
    /// Un mot vient d'entrer dans les mots à laisser tels quels (« Ne plus corriger ») : la page Plume le relit.
    var onKeptWordsChanged: () -> Void = {}
    /// Le tap de Tab, tenu par l'app (menu, abandon) ; nil : la touche de correction est le seul geste.
    var acceptTap: AcceptKeyTap? {
        didSet { updateHint() }
    }

    private var machine: LiveCorrectionMachine
    private var rules: LiveCorrectionAppRules
    private let habits = CorrectionHabits()
    private let panel = SuggestionPanel()
    private let overlay = UnderlineOverlay()
    private lazy var selection = SelectionCorrector(
        rules: { [weak self] in self?.rules ?? LiveCorrectionAppRules() },
        filter: { [weak self] in self?.habits.filter($0, for: $1) ?? $0 },
        onBusyChanged: { [weak self] isBusy in isBusy ? self?.suspend(.selection) : self?.unsuspend(.selection) }
    )
    private let electron = ElectronAccessibility()
    private lazy var hover = UnderlineHover(
        onHover: { [weak self] index in self?.hovered(index) },
        onScroll: { [weak self] in self?.focusMoved() },
        keepsHover: { [weak self] in self?.hoverZoneContains(NSEvent.mouseLocation) ?? false }
    )
    /// La dernière app (autre que Souffle) passée au premier plan : celle du menu et des choix par app.
    private(set) var currentApp: RecentApp?
    /// Pourquoi la machine est suspendue : une dictée en cours, la pause d'une heure.
    private var suspensions: Set<Suspension> = []
    private var pauseTimer: Timer?
    /// La suggestion montrée : ce qu'elle proposait, pour apprendre de son acceptation.
    private var shown: LiveCorrectionMachine.Suggestion?
    /// La suggestion à l'écran (ou en train d'y être placée) ; nil dès qu'elle est cachée.
    private var showingToken: UInt64?
    private var underlined: Underlined?
    private var tickTimer: Timer?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var request: Request?
    private var anchor: Anchor?
    private var failuresInARow = 0
    private var accept: Accept?
    /// Le dernier collage réussi : l'app et le champ où un ⌘Z peut remettre le curseur.
    private var pasted: Pasted?
    /// Le geste de l'acceptation que la machine est en train de traiter.
    private var gesture = Gesture.key(.rightOption)

    private enum Suspension {
        case dictation
        case pause
        /// Un texte sélectionné se corrige : une seule carte à la fois.
        case selection
    }

    init(rules: LiveCorrectionAppRules = Preferences.liveCorrectionRules) {
        self.rules = rules
        machine = LiveCorrectionMachine(mode: rules.defaultMode)
    }

    func start() {
        guard workspaceObservers.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        workspaceObservers = [
            center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] notification in
                let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                MainActor.assumeIsolated { self?.appActivated(app) }
            },
        ]
        workspaceObservers.append(center.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) {
            [weak self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated { if let app { self?.electron.forget(app.processIdentifier) } }
        })
        // Un autre bureau (au trackpad), la veille : sans touche ni clic, les soulignements resteraient par-dessus.
        let departures = [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.screensDidSleepNotification]
        workspaceObservers += departures.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.focusMoved() }
            }
        }
        appActivated(NSWorkspace.shared.frontmostApplication)
        if let until = Preferences.liveCorrectionPausedUntil, until > Date() { pause(until: until) }
    }

    /// Tout s'arrête : plus de demande, plus de suggestion, plus de minuterie (la machine suspendue n'en veut plus).
    func stop() {
        workspaceObservers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        workspaceObservers = []
        pauseTimer?.invalidate()
        pauseTimer = nil
        electron.releaseAll()
        selection.cancel()
        execute(machine.suspend())
    }

    // MARK: - Réglages

    /// Les choix par app ou le mode par défaut ont changé (Plume, menu) : le mode de l'app courante suit.
    func reloadRules() {
        rules = Preferences.liveCorrectionRules
        updateMode()
    }

    /// Le mode qui s'applique dans l'app courante ; nil : « Jamais ».
    var currentMode: CorrectionMode? {
        rules.mode(for: currentApp?.bundleID)
    }

    var isPaused: Bool {
        suspensions.contains(.pause)
    }

    /// « Pause pendant 1 heure » : rien n'est lu jusqu'à `until`, même après une relance.
    func pause(until: Date) {
        Preferences.liveCorrectionPausedUntil = until
        pauseTimer?.invalidate()
        pauseTimer = Timer.scheduledTimer(withTimeInterval: max(until.timeIntervalSinceNow, 0), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.resumeFromPause() }
        }
        suspend(.pause)
    }

    func resumeFromPause() {
        Preferences.liveCorrectionPausedUntil = nil
        pauseTimer?.invalidate()
        pauseTimer = nil
        unsuspend(.pause)
    }

    private func suspend(_ reason: Suspension) {
        let wasRunning = suspensions.isEmpty
        suspensions.insert(reason)
        if wasRunning { execute(machine.suspend()) }
    }

    private func unsuspend(_ reason: Suspension) {
        guard suspensions.remove(reason) != nil, suspensions.isEmpty else { return }
        execute(machine.resume(at: Self.now))
    }

    /// L'app au premier plan change : elle rejoint les apps récentes, et son mode s'applique. Souffle lui-même ne
    /// compte pas : on y règle, on n'y tape pas.
    private func appActivated(_ app: NSRunningApplication?) {
        if let app, let bundleID = app.bundleIdentifier, bundleID != Bundle.main.bundleIdentifier {
            let recent = RecentApp(bundleID: bundleID, name: app.localizedName ?? bundleID, lastSeen: Date())
            currentApp = recent
            if rules.canChoose(for: bundleID) {
                Preferences.liveCorrectionRecentApps = RecentApp.record(recent, in: Preferences.liveCorrectionRecentApps)
            }
        }
        focusMoved()
        updateMode()
    }

    /// Dans une app « Jamais », le mode importe peu : rien n'y est lu (règles vérifiées avant chaque lecture).
    private func updateMode() {
        if let app = NSWorkspace.shared.frontmostApplication {
            rules.isEnabled(bundleID: app.bundleIdentifier) ? electron.ask(app) : electron.release(app.processIdentifier)
        }
        execute(machine.setMode(currentMode ?? rules.defaultMode))
    }

    // MARK: - Événements

    /// Instants en secondes depuis le démarrage (`NSEvent.timestamp`).
    func keystroke(at time: Double, kind: TypingKeyRule.Kind) {
        selection.cancel()
        execute(machine.keystroke(at: time, kind: kind))
    }

    /// Échap, vu passivement : annule une application en cours, sinon écarte la suggestion.
    func escape(at time: Double) {
        selection.cancel()
        execute(machine.escape(at: time))
    }

    /// Un Tab seul, vu passivement : le tap ne peut l'avoir avalé que s'il existe et que ce n'est pas une répétition.
    func plainTab(at time: Double, isRepeat: Bool) {
        selection.cancel()
        execute(machine.plainTab(at: time, swallowable: acceptTap != nil && !isRepeat))
    }

    /// ⌘Z, vu passivement : il rend peut-être une correction automatique.
    func undo(at time: Double) {
        selection.cancel()
        execute(machine.undo(at: time))
    }

    func focusMoved() {
        selection.cancel()
        execute(machine.focusChanged())
    }

    /// Le tap a avalé un Tab à `swallowedAt` (même horloge que `NSEvent.timestamp`).
    func tabAccepted(swallowedAt: Double) {
        acceptGesture(.tab, swallowedAt: swallowedAt)
    }

    /// La touche de correction, choisie par la personne : elle accepte, que Tab le fasse aussi ou non. Sur demande, elle
    /// est le seul déclencheur : le tap n'y est jamais armé. Rien de montré et un texte sélectionné : c'est lui qu'elle
    /// corrige, dans tous les modes.
    func correctionKeyPressed() {
        guard machine.isFree || selection.isBusy else {
            acceptGesture(.key(Preferences.correctionGesture), swallowedAt: nil)
            return
        }
        guard suspensions.isSubset(of: [.selection]) else { return }
        selection.keyPressed { [weak self] in
            self?.acceptGesture(.key(Preferences.correctionGesture), swallowedAt: nil)
        }
    }

    /// Souffle vient de coller `text` : il ne déclenche jamais de requête à lui seul, mais une ligne où l'on tape ensuite
    /// part en entier, dictée comprise.
    func dictated(_ text: String) {
        machine.dictated(text)
    }

    /// Pendant une dictée, rien n'est lu ni envoyé.
    func dictationActiveChanged(_ isActive: Bool) {
        if isActive { selection.cancel() }
        isActive ? suspend(.dictation) : unsuspend(.dictation)
    }

    /// L'indice suit le tap et la touche choisie, relue à chaque suggestion.
    private func updateHint() {
        panel.acceptHint = acceptTap == nil ? .gesture(Preferences.correctionGesture) : .tab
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
            case .hide: hide()
            case .arm(let until): acceptTap?.arm(untilNanos: UInt64(until * 1e9))
            case .disarm: acceptTap?.disarm()
            case .apply(let token, let edit, let expected, let cursorAfter):
                apply(token: token, edit: edit, expected: expected, cursorAfter: cursorAfter)
            case .cancelApply(let token): if accept?.token == token { accept?.cancelled.withLock { $0 = true } }
            case .copyFallback(let corrected): copyFallback(corrected)
            case .replayAcceptKey:
                if accept == nil { AcceptKeyTap.replayTab() } else { accept?.replayPending = true }
            case .flash(let ranges, let corrected): flash(ranges, in: corrected)
            case .ignored(let suggestion): ignored(suggestion)
            case .undoneAlone(let suggestion): undoneAlone(suggestion)
            case .restoreCaretAfterUndo(let token, let edit, let expected, let cursorBefore):
                restoreCaretAfterUndo(token: token, edit: edit, expected: expected, cursorBefore: cursorBefore)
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
            let bundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
            guard rules.isEnabled(bundleID: bundleID) else {
                fieldArrived(nil, token: token)
                return
            }
            let startedAt = Self.now
            let field = await FocusedTextReader.readField()
            fieldArrived(field, token: token)
            if request?.token != token { logReadWithoutRequest(field?.snapshot, bundleID: bundleID, startedAt: startedAt) }
        }
    }

    private func fieldArrived(_ field: CorrectionField?, token: UInt64) {
        // L'app au premier plan a pu changer pendant la lecture : la règle est revérifiée sur celle du champ lu.
        let field = field.flatMap { rules.isEnabled(bundleID: $0.snapshot.bundleID) ? $0 : nil }
        if let field {
            anchor = Anchor(token: token, caret: field.caretRect, element: field.elementFrame,
                            bundleID: field.snapshot.bundleID, fieldID: field.snapshot.fieldID)
        }
        execute(machine.fieldRead(field?.snapshot, token: token, at: Self.now))
    }

    private func startRequest(token: UInt64, block: TextBlock) {
        request?.task.cancel()
        let bundleID = anchor?.token == token ? anchor?.bundleID : nil
        let style = AppStyle.forApp(bundleID: bundleID)
        let corrector = LiveCorrector(client: AnthropicClient(access: Credentials.access))
        let stillTyping = machine.mode.readsAfterPause
        let extras = Preferences.correctionExtras
        let task = Task { [weak self] in
            let result: Result<CorrectionReply?, AnthropicError>
            do throws(AnthropicError) {
                result = .success(try await corrector.correct(block, style: style, extras: extras, stillTyping: stillTyping))
            } catch {
                result = .failure(error)
            }
            guard !Task.isCancelled else { return }
            self?.requestFinished(token: token, result: result)
        }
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
            // Mots ignorés deux fois et mots du dictionnaire retirés avant que la machine ne voie la réponse.
            let reply = habits.filter(reply, for: request.block)
            // Relus à chaque réponse : effacer l'historique les efface aussi.
            machine.neverAlone = request.bundleID.map(habits.neverAlone(in:)) ?? []
            // En automatique, un collage venu de la réponse n'a pas de geste.
            if machine.mode == .automatic { gesture = .alone }
            let actions = machine.replyArrived(token: token, reply: reply, at: Self.now)
            log(request, outcome: Self.outcome(of: reply, for: request.block, actions: actions))
            execute(actions)
        case .failure(let error):
            switch error {
            case .timeout, .souffle(.timeout): log(request, outcome: "timeout")
            default: log(request, outcome: "error")
            }
            recordFailure(error)
            execute(machine.requestFailed(token: token))
        }
    }

    /// La machine ne dit pas pourquoi elle ne montre rien : sans suggestion, une réponse illisible est une erreur,
    /// une réponse sans changement est propre, une réponse qui touche aux sauts de ligne est refusée (`linebreaks`),
    /// une réécriture est écartée, et le reste avait déjà été refusé sur cette ligne.
    private static func outcome(of reply: CorrectionReply?, for block: TextBlock, actions: [Action]) -> String {
        if actions.contains(where: { if case .show = $0 { true } else { false } }) { return "shown" }
        if actions.contains(where: { if case .apply = $0 { true } else { false } }) { return "applied" }
        guard let reply else { return "error" }
        let diff = CorrectionDiff(original: block.text, corrected: reply.corrected)
        if !reply.shouldCorrect || diff.isEmpty { return "clean" }
        if !diff.keepsLineBreaks { return "linebreaks" }
        return diff.isRewrite ? "rewrite" : "refused-before"
    }

    private func show(_ suggestion: LiveCorrectionMachine.Suggestion) {
        updateHint()
        showingToken = suggestion.token
        shown = suggestion
        if machine.mode.showsAfterPlacement {
            underline(suggestion)
        } else {
            showCard(suggestion)
        }
    }

    private func showCard(_ suggestion: LiveCorrectionMachine.Suggestion) {
        let anchor = self.anchor?.token == suggestion.token ? self.anchor : nil
        let origin = GhostPlacement.origin(panelSize: panel.size(for: panel.content(for: suggestion)), caret: anchor?.caret,
                                           element: anchor?.element, screens: .current)
        panel.show(suggestion, at: origin)
    }

    private func hide() {
        showingToken = nil
        underlined = nil
        hover.stop()
        overlay.hide()
        panel.hide()
    }

    // MARK: - Soulignements

    /// Mode « Discrète » : chaque mot à corriger est souligné là où il est. Si l'accessibilité ne sait en placer
    /// aucun, la carte le remplace. Le tap ne s'arme qu'une fois l'un ou l'autre à l'écran.
    private func underline(_ suggestion: LiveCorrectionMachine.Suggestion) {
        let spans = CorrectionSpan.spans(of: suggestion)
        let token = suggestion.token
        let fieldID = anchor?.token == token ? anchor?.fieldID : nil
        Task { [weak self] in
            guard let self else { return }
            let rects = await underlineRects(for: spans.map(\.range), in: suggestion.block, fieldID: fieldID)
            // Cachée entre-temps (frappe, clic, défilement, autre app) : rien à montrer.
            guard showingToken == token else { return }
            // Autre champ, ou paragraphe changé (un Tab passé avant l'armement) : les plages ne désignent plus les
            // mêmes mots. Jamais vue, donc pas refusée ; mais redemander à chaque pause ne la placerait pas mieux.
            guard let rects else {
                execute(machine.setAside())
                return
            }
            let isPlaced = place(spans, at: rects)
            if !isPlaced { showCard(suggestion) }
            execute(machine.shown(token: token, at: Self.now, asCard: !isPlaced))
            if isPlaced { await followPlacement(of: spans, in: suggestion, fieldID: fieldID) }
        }
    }

    /// Faux si aucun mot n'a de place à l'écran.
    private func place(_ spans: [CorrectionSpan], at rects: [CGRect?]) -> Bool {
        let screenRects = rects.map { $0.map(Self.screenRect) }
        guard screenRects.contains(where: { $0 != nil }) else { return false }
        panel.hide()
        underlined = Underlined(spans: spans, accessibilityRects: rects, screenRects: screenRects)
        overlay.show(screenRects)
        hover.start(rects: screenRects)
        return true
    }

    /// Une page qui se recompose, un document partagé, une fenêtre fermée par son app : rien de tout cela n'est une
    /// touche ni un clic. Les soulignements suivent leurs mots, ou partent avec eux, sans compter comme un refus.
    private func followPlacement(of spans: [CorrectionSpan], in suggestion: LiveCorrectionMachine.Suggestion, fieldID: Int?) async {
        // Une app occupée ne répond pas à temps, comme si le texte était parti : il faut deux lectures de suite.
        var hasMissed = false
        while showingToken == suggestion.token {
            try? await Task.sleep(for: Self.placementCheckInterval)
            guard showingToken == suggestion.token else { return }
            let rects = await underlineRects(for: spans.map(\.range), in: suggestion.block, fieldID: fieldID)
            guard showingToken == suggestion.token else { return }
            let isPlaced = rects.map { $0 == underlined?.accessibilityRects || place(spans, at: $0) } ?? false
            if !isPlaced, hasMissed {
                focusMoved()
                return
            }
            hasMissed = !isPlaced
        }
    }

    /// Même contrôle que la lecture : l'app au premier plan, prise dans le même tour du thread principal, doit être
    /// permise ; le champ doit être celui qui a été lu, le paragraphe `expected` toujours là.
    private func underlineRects(for ranges: [Range<Int>], in expected: TextBlock, fieldID: Int?) async -> [CGRect?]? {
        guard let fieldID, rules.isEnabled(bundleID: NSWorkspace.shared.frontmostApplication?.bundleIdentifier) else {
            return nil
        }
        return await FocusedTextReader.underlineRects(for: ranges, in: expected, fieldID: fieldID)
    }

    private static func screenRect(_ accessibilityRect: CGRect) -> CGRect {
        AccessibilityGeometry.appKitRect(accessibilityRect,
                                         primaryHeight: AccessibilityGeometry.primary(of: .current)?.frame.maxY ?? 0)
    }

    /// La souris est sur un mot souligné : sa carte courte, posée comme la suggestion près du curseur.
    private func hovered(_ index: Int?) {
        underlined?.hovered = index
        guard let underlined, let index, underlined.spans.indices.contains(index) else {
            panel.hide()
            return
        }
        let span = underlined.spans[index]
        updateHint()
        panel.onNeverCorrect = { [weak self] in self?.neverCorrect(span) }
        let origin = GhostPlacement.origin(panelSize: panel.size(for: panel.content(for: span)),
                                           caret: underlined.accessibilityRects[index],
                                           element: nil, screens: .current)
        panel.show(span, at: origin)
    }

    /// Du mot survolé à sa carte, l'écart compris : la souris peut aller de l'un à l'autre sans que la carte parte.
    private func hoverZoneContains(_ point: CGPoint) -> Bool {
        guard let underlined, let index = underlined.hovered, let word = underlined.screenRects[index],
              let card = panel.cardFrame else { return false }
        return word.union(card).contains(point)
    }

    /// Mode sur demande, après le collage : les mots corrigés brillent une seconde, à leur place dans le champ, si le
    /// paragraphe corrigé y est encore tel quel.
    private func flash(_ ranges: [Range<Int>], in corrected: TextBlock) {
        let fieldID = anchor?.fieldID
        Task { [weak self] in
            guard let self, let rects = await underlineRects(for: ranges, in: corrected, fieldID: fieldID) else { return }
            overlay.flash(rects.map { $0.map(Self.screenRect) })
        }
    }

    // MARK: - Acceptation

    private func acceptGesture(_ gesture: Gesture, swallowedAt: Double?) {
        self.gesture = gesture
        let actions = machine.acceptGesture(swallowedAt: swallowedAt)
        let applies = actions.contains { if case .apply = $0 { true } else { false } }
        let reads = actions.contains { if case .readField = $0 { true } else { false } }
        execute(actions)
        // Rien à appliquer : le geste est journalisé quand même, avec le sort du Tab ; sauf le déclenchement sur
        // demande, qui n'accepte rien (son acceptation est journalisée à l'application).
        if !applies, !reads {
            logAccept(gesture: gesture, bundleID: nil, outcome: "none",
                      tabReplayed: actions.contains(.replayAcceptKey), startedAt: Self.now)
        }
    }

    private func apply(token: UInt64, edit: TextEdit, expected: TextBlock, cursorAfter: Int) {
        let read = anchor?.token == token ? anchor : nil
        let accept = Accept(token: token, gesture: gesture, bundleID: read?.bundleID, fieldID: read?.fieldID,
                            startedAt: Self.now)
        self.accept = accept
        let cancelled = accept.cancelled
        let suggestionApp = accept.bundleID
        Task { [weak self] in
            guard let self else { return }
            // Même tour du thread principal que la relecture : l'app au premier plan est celle de la suggestion,
            // toujours permise. Sinon (activée entre le Tab et la notification), rien n'est lu.
            let frontmost = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
            guard rules.allowsAccept(frontmostBundleID: frontmost, suggestionBundleID: suggestionApp) else {
                applyFinished(token: token, outcome: .stale)
                return
            }
            let outcome = await CorrectionInserter.apply(edit, expected: expected, cursorAfter: cursorAfter,
                                                         isCancelled: { cancelled.withLock { $0 } })
            applyFinished(token: token, outcome: outcome)
        }
    }

    private func applyFinished(token: UInt64, outcome: LiveCorrectionMachine.ApplyOutcome) {
        guard accept?.token == token else { return }
        // Annulée par une frappe, la machine est déjà passée à autre chose : ceci ne rend alors rien.
        execute(machine.applyFinished(token: token, outcome: outcome, at: Self.now))
        guard let accept else { return }
        self.accept = nil
        if outcome == .applied { pasted = Pasted(token: token, bundleID: accept.bundleID, fieldID: accept.fieldID) }
        if outcome == .applied, let shown, shown.token == token { habits.accepted(shown, in: accept.bundleID) }
        // Une frappe a pu demander le Tab alors que Cmd+V était déjà parti : il n'est alors plus rendu.
        let replaysTab = accept.replayPending && ApplyCancelRule.replaysSwallowedTab(after: outcome)
        if replaysTab { AcceptKeyTap.replayTab() }
        logAccept(gesture: accept.gesture, bundleID: accept.bundleID, outcome: "\(outcome)",
                  tabReplayed: replaysTab, startedAt: accept.startedAt)
    }

    /// ⌘Z juste après un collage : l'app rend le texte d'origine, Notes le laisse sélectionné. Le curseur revient où
    /// il était avant le collage, seulement dans l'app et le champ de ce collage (même élément d'accessibilité), avec
    /// les contrôles de l'acceptation (`allowsAccept`, puis lecture sans champ mot de passe ni saisie sécurisée).
    private func restoreCaretAfterUndo(token: UInt64, edit: TextEdit, expected: TextBlock, cursorBefore: Int) {
        guard let pasted, pasted.token == token, let fieldID = pasted.fieldID else {
            logUndo(bundleID: nil, restored: false)
            return
        }
        self.pasted = nil
        Task { [weak self] in
            guard let self else { return }
            // Même tour du thread principal que la relecture : l'app au premier plan est celle du collage.
            let frontmost = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
            guard rules.allowsAccept(frontmostBundleID: frontmost, suggestionBundleID: pasted.bundleID) else {
                logUndo(bundleID: pasted.bundleID, restored: false)
                return
            }
            let restored = await CorrectionInserter.restoreCaretAfterUndo(edit, expected: expected, cursorBefore: cursorBefore,
                                                                         fieldID: fieldID)
            logUndo(bundleID: pasted.bundleID, restored: restored)
        }
    }

    private func logUndo(bundleID: String?, restored: Bool) {
        let caret = restored ? "restored" : "skipped"
        Log.liveCorrection.info("correction undo app=\(bundleID ?? "unknown", privacy: .public) caret=\(caret, privacy: .public)")
    }

    // MARK: - Ce qui s'apprend

    /// Une suggestion vue puis refusée. Si on ne fait plus qu'ignorer dans cette app, Souffle dit une fois, près du
    /// curseur, où la régler.
    private func ignored(_ suggestion: LiveCorrectionMachine.Suggestion) {
        let bundleID = anchor?.token == suggestion.token ? anchor?.bundleID : nil
        guard habits.ignored(suggestion, in: bundleID, at: Self.now) else { return }
        let name = currentApp?.bundleID.lowercased() == bundleID?.lowercased() ? currentApp?.name : nil
        notify(Self.ignoredNotice(app: name))
    }

    static func ignoredNotice(app: String?) -> String {
        "Trop de suggestions \(app.map { "dans \($0)" } ?? "ici")\u{00A0}? Réglez-les depuis l’icône Souffle, en haut de l’écran."
    }

    /// ⌘Z juste après une correction automatique : l'app a rendu le texte ; ces mots ne se corrigent plus seuls ici.
    /// Le ⌘Z reste dans la même app que le collage : changer d'app ferme la fenêtre d'annulation.
    private func undoneAlone(_ suggestion: LiveCorrectionMachine.Suggestion) {
        guard let bundleID = currentApp?.bundleID else { return }
        habits.undoneAlone(suggestion, in: bundleID)
        Log.liveCorrection.info("correction undone app=\(bundleID, privacy: .public)")
    }

    /// Clic droit sur la carte d'un mot souligné : ce mot ne sera plus corrigé. La suggestion part sans compter
    /// comme ignorée.
    private func neverCorrect(_ span: CorrectionSpan) {
        habits.neverCorrect(span.from)
        onKeptWordsChanged()
        execute(machine.setAside())
    }

    /// Un avis près du curseur lu.
    private func notify(_ message: String) {
        let origin = GhostPlacement.origin(panelSize: panel.size(for: .notice(message)), caret: anchor?.caret,
                                           element: anchor?.element, screens: .current)
        panel.flash(message, at: origin, for: Self.stepBackNoticeDuration)
    }

    /// L'app a refusé la sélection : le paragraphe corrigé reste dans le presse-papier, à coller soi-même.
    private func copyFallback(_ corrected: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(corrected, forType: .string)
        // Près du curseur lu : en « Discrète » ou sur demande, aucune carte n'a forcément été montrée avant.
        let size = panel.size(for: .notice(Self.copiedNotice))
        let origin = GhostPlacement.origin(panelSize: size, caret: anchor?.caret, element: anchor?.element,
                                           screens: .current)
        panel.flash(Self.copiedNotice, at: origin, for: Self.noticeDuration)
    }

    // MARK: - Échecs de suite

    private func recordSuccess() {
        if failuresInARow >= Self.failuresBeforeStatus { onStatusChanged(nil) }
        failuresInARow = 0
    }

    /// Seuls la clé, le compte et le réseau se signalent : une surcharge ou une erreur du serveur passe d'elle-même.
    private func recordFailure(_ error: AnthropicError) {
        let status: Status
        switch error {
        case .keyRejected, .noCredit: status = .keyRefused
        case .offline, .timeout, .souffle(.offline), .souffle(.timeout): status = .offline
        case .souffle(let error) where !error.mayPassOnRetry: status = .refused(error)
        case .overloaded, .server, .invalidRequest, .souffle: return
        }
        failuresInARow += 1
        if failuresInARow >= Self.failuresBeforeStatus { onStatusChanged(status) }
    }

    /// Comptes, durée, issue et identifiant de l'app : jamais de texte, jamais de touche.
    private func logAccept(gesture: Gesture, bundleID: String?, outcome: String, tabReplayed: Bool, startedAt: Double) {
        let tab = gesture == .tab ? (tabReplayed ? "replayed" : "dropped") : "none"
        let ms = Int((Self.now - startedAt) * 1000)
        Log.liveCorrection.info("""
        correction accept app=\(bundleID ?? "unknown", privacy: .public) gesture=\(gesture.logName, privacy: .public) \
        outcome=\(outcome, privacy: .public) tab=\(tab, privacy: .public) ms=\(ms, privacy: .public)
        """)
    }

    /// Pourquoi une pause n'a rien demandé. `notice` : gardé assez longtemps pour relire la journée.
    private func logReadWithoutRequest(_ field: FieldSnapshot?, bundleID: String?, startedAt: Double) {
        let ms = Int((Self.now - startedAt) * 1000)
        let reason = machine.silence?.rawValue ?? "left"
        let length = field?.text.utf16.count ?? 0
        Log.liveCorrection.notice("""
        correction read app=\(bundleID ?? "unknown", privacy: .public) ms=\(ms, privacy: .public) \
        outcome=\(reason, privacy: .public) length=\(length, privacy: .public) cursor=\(field?.cursorUTF16 ?? 0, privacy: .public)
        """)
    }

    /// Comptes, durée, issue et identifiant de l'app : jamais de texte.
    private func log(_ request: Request, outcome: String) {
        let ms = Int((Self.now - request.startedAt) * 1000)
        Log.liveCorrection.notice("""
        correction request app=\(request.bundleID ?? "unknown", privacy: .public) ms=\(ms, privacy: .public) \
        words=\(request.block.wordCount, privacy: .public) outcome=\(outcome, privacy: .public)
        """)
    }
}
