/// La correction en direct, de la frappe à l'acceptation, en une seule machine à états : attente d'une pause,
/// lecture du champ, demande de correction, suggestion affichée, application. Logique pure : les instants (secondes
/// depuis le démarrage du Mac, horloge de `NSEvent.timestamp`) sont fournis par l'appelant, qui exécute les actions.
public struct LiveCorrectionMachine: Sendable {
    public struct Timing: Sendable {
        /// Pause de frappe avant de lire le champ.
        public var idle: Double = 0.8
        public var requestTimeout: Double = 5
        /// La carte couvre du texte : elle s'efface seule. Les soulignements restent.
        public var cardLifetime: Double = 15
        /// Durée du bail du tap clavier, renouvelé à chaque `tick` tant que la suggestion est affichée.
        public var armLease: Double = 0.5
        /// Mode automatique : le reste n'est souligné qu'une fois le flash des mots corrigés passé.
        public var flash: Double = 1
        /// Un ⌘Z, première touche après un collage (acceptation ou mode automatique), le rend pendant ce délai.
        public var undoWindow: Double = 30

        public init() {}
    }

    public struct Suggestion: Equatable, Sendable {
        public let token: UInt64
        public let block: TextBlock
        public let corrected: String
        /// Plages relatives au paragraphe.
        public let diff: CorrectionDiff
        /// Curseur au moment de la lecture, absolu dans le champ.
        public let cursorUTF16: Int
        /// Les changements tels que le modèle les décrit, avec leur catégorie.
        public let described: [CorrectionReply.Change]
        /// Le dernier mot de la ligne attend d'être fini (`CorrectionReply.holdsLastWord`).
        public var holdsLastWord = false
    }

    public enum ApplyOutcome: Equatable, Sendable {
        case applied, stale, refused
        /// Annulée avant Cmd+V : rien n'a été collé.
        case cancelled
        /// Le Tab avalé ne doit pas être rendu : Cmd+V est parti puis le focus a quitté le champ, ou les mots à remplacer
        /// sont peut-être encore sélectionnés.
        case cancelledWithoutTab
    }

    public enum Action: Equatable, Sendable {
        case readField(token: UInt64)
        case request(token: UInt64, block: TextBlock)
        case cancelRequest(token: UInt64)
        case show(Suggestion)
        case hide
        case arm(untilSeconds: Double)
        case disarm
        /// `edit` est absolu dans le champ ; `cursorAfter` est où remettre le curseur après le collage.
        case apply(token: UInt64, edit: TextEdit, expected: TextBlock, cursorAfter: Int)
        case cancelApply(token: UInt64)
        /// La sélection a été refusée par l'app : le paragraphe corrigé part dans le presse-papier.
        case copyFallback(String)
        /// Le Tab avalé n'a rien accepté : le rendre à l'app.
        case replayAcceptKey
        /// Une suggestion vue puis refusée par Échap : de quoi apprendre les mots que l'on ne veut pas voir corrigés.
        case ignored(Suggestion)
        /// Mode `onDemand` : les mots corrigés, à leur place dans le champ après le collage, brillent un instant ;
        /// seulement si le paragraphe corrigé (`in`) est encore là, tel quel.
        case flash(ranges: [Range<Int>], in: TextBlock)
        /// ⌘Z juste après : l'app a rendu le texte ; ces mots ne doivent plus se corriger seuls dans cette app.
        case undoneAlone(Suggestion)
        /// ⌘Z juste après un collage, accepté ou automatique : si l'app laisse le texte rendu sélectionné (la plage
        /// d'origine de `edit`, absolue dans le champ), le curseur revient à `cursorBefore`
        /// (`ApplyCancelRule.undoStep`). Seulement dans le champ de ce collage.
        case restoreCaretAfterUndo(token: UInt64, edit: TextEdit, expected: TextBlock, cursorBefore: Int)
    }

    enum State: Equatable {
        case idle
        /// La pause se mesure depuis `lastKeyAt`, le seul horodatage de la dernière frappe.
        case typing
        case reading(token: UInt64)
        case requesting(token: UInt64, block: TextBlock, cursor: Int, since: Double)
        /// `onScreen` : la suggestion est visible (carte, ou soulignements placés) ; avant, rien ne l'accepte.
        /// `hidesAt` : fin d'affichage de la carte ; jamais pour les soulignements.
        case showing(Suggestion, hidesAt: Double, onScreen: Bool)
        case applying(Suggestion, swallowedAt: Double?)
        /// Mode automatique : les changements sûrs se collent ; `rest` sera souligné après.
        case correctingAlone(Suggestion, rest: Suggestion?)
        /// Mode automatique : les mots collés brillent ; `rest` attend la fin du flash.
        case flashing(rest: Suggestion, until: Double)
        case suspended
    }

    /// Le dernier collage, que ⌘Z peut encore rendre.
    private struct Undoable {
        enum Origin {
            /// Un geste l'a accepté : ⌘Z reste une frappe, rien ne s'apprend.
            case accepted
            /// Mode automatique : ⌘Z apprend les mots à ne plus corriger seuls.
            case alone
        }

        let origin: Origin
        let suggestion: Suggestion
        let appliedAt: Double
    }

    /// Pourquoi une lecture n'a rien demandé, pour les journaux.
    public enum Silence: String, Sendable {
        case unreadable
        /// Ligne vide, trop courte, trop longue, ou coupée par la fenêtre lue.
        case noLine = "no-line"
        case dictated
        /// Déjà corrigée, refusée ou sans faute.
        case settled
    }

    private static let maxSettled = 50
    /// Une app qui se réveille (Electron, première lecture) ne montre pas tout de suite son champ : on y retourne.
    private static let rereadDelays: [Double] = [1, 3]

    private(set) var state: State = .idle
    public private(set) var mode: CorrectionMode
    private let timing: Timing
    private var dictatedLines = DictatedLines()
    private var lastToken: UInt64 = 0
    /// Dernière touche vue qui a atteint l'app (lettre, Tab, Échap, ⌘Z…), même suspendue : le seul horodatage de la
    /// frappe. La pause se mesure depuis elle, un Tab avalé avant elle n'est plus rendu, et rien n'est accepté si elle
    /// suit la lecture.
    private var lastKeyAt: Double?
    /// Depuis la dernière frappe : lectures refaites, et l'instant de la prochaine.
    private var rereads = 0
    private var rereadAt: Double?
    public private(set) var silence: Silence?
    /// Début de la lecture qui a produit la suggestion montrée.
    private var readAt: Double = 0
    /// Fin du bail demandé au tap : un Tab simple vu avant a été avalé par lui, il n'a pas atteint l'app. Remis à
    /// l'instant du Tab qui accepte, ou à zéro, quand le tap est désarmé.
    private var armedUntil: Double = 0
    /// Lignes déjà traitées (propres, refusées, corrigées) : on ne les redemande pas tant qu'ils ne changent pas.
    private var settled: [String] = []
    private var refused = RefusedChanges()
    private var undoable: Undoable?
    /// Mode automatique : les mots que l'app au premier plan ne veut plus voir corrigés seuls (fournis par l'appelant).
    public var neverAlone: [String] = []

    public init(timing: Timing = Timing(), mode: CorrectionMode = .suggestion) {
        self.timing = timing
        self.mode = mode
    }

    /// Vrai tant que le temps fait évoluer l'état : l'appelant doit alors appeler `tick` régulièrement.
    public var needsTick: Bool {
        switch state {
        case .typing, .requesting, .showing, .flashing: true
        case .idle, .reading, .applying, .correctingAlone, .suspended: false
        }
    }

    /// Rien de montré, de demandé ni de collé : la touche de correction peut servir à un texte sélectionné.
    public var isFree: Bool {
        switch state {
        case .idle, .typing, .reading: true
        case .requesting, .showing, .applying, .correctingAlone, .flashing, .suspended: false
        }
    }

    // MARK: - Événements

    /// Toute touche de l'utilisateur, sauf un Tab sans modificateur (il n'arrive que par `acceptGesture`). Toutes
    /// écartent ce qui est montré ; seule une vraie frappe (`TypingKeyRule`) fait lire la ligne après la pause.
    public mutating func keystroke(at time: Double, kind: TypingKeyRule.Kind = .typing) -> [Action] {
        lastKeyAt = max(lastKeyAt ?? time, time)
        rereads = 0
        rereadAt = nil
        undoable = nil
        if state == .suspended { return [] }
        let actions = leave(keyAt: time)
        // Sur demande, la frappe ne fait rien attendre : seul le geste lit le champ.
        state = mode.readsAfterPause && awaitsRead(after: kind) ? .typing : .idle
        return actions
    }

    /// ⌘S ou Échap laisse l'attente d'une frappe en cours ; toute autre touche qui n'écrit rien y met fin.
    private func awaitsRead(after kind: TypingKeyRule.Kind) -> Bool {
        switch (kind, state) {
        case (.typing, _), (.neutral, .typing), (.neutral, .reading): true
        case (.neutral, _), (.other, _): false
        }
    }

    /// Autre app, autre champ, ou clic (le curseur a pu bouger).
    public mutating func focusChanged() -> [Action] {
        undoable = nil
        if state == .suspended { return [] }
        let actions = leave()
        state = .idle
        return actions
    }

    public mutating func tick(at time: Double) -> [Action] {
        switch state {
        case .typing where time >= rereadAt ?? ((lastKeyAt ?? time) + timing.idle):
            lastToken += 1
            readAt = time
            state = .reading(token: lastToken)
            return [.readField(token: lastToken)]
        case .requesting(let token, _, _, let since) where time - since >= timing.requestTimeout:
            state = .idle
            return [.cancelRequest(token: token)]
        case .showing(_, let hidesAt, let onScreen):
            guard time < hidesAt else {
                let actions = leave()
                state = .idle
                return actions
            }
            return onScreen ? [arm(at: time)] : []
        case .flashing(let rest, let until) where time >= until:
            state = .showing(rest, hidesAt: .infinity, onScreen: false)
            return [.show(rest)]
        default:
            return []
        }
    }

    /// Résultat de `readField` ; nil : pas de champ, champ sécurisé, app exclue ou lecture trop lente.
    public mutating func fieldRead(_ field: FieldSnapshot?, token: UInt64, at time: Double) -> [Action] {
        guard state == .reading(token: token) else { return [] }
        state = .idle
        if let field { refused.fieldRead(field) }
        guard let field, !field.hasUnreliableCursor else {
            silence = .unreadable
            readAgain(at: time)
            return []
        }
        guard let block = TextBlock.around(field) else {
            silence = .noLine
            return []
        }
        // Sur demande, l'utilisateur a demandé : aucune ligne n'est écartée.
        silence = mode.readsAfterPause ? reasonToLeave(block) : nil
        guard silence == nil else { return [] }
        state = .requesting(token: token, block: block, cursor: field.cursorUTF16, since: time)
        return [.request(token: token, block: block)]
    }

    /// À chaque pause, une ligne tapée est demandée dès que son texte a changé : la fin d'une phrase compte autant que
    /// son début.
    private func reasonToLeave(_ block: TextBlock) -> Silence? {
        if settled.contains(Self.settledKey(block.text)) || settled.contains(Self.openKey(block.text)) { return .settled }
        return dictatedLines.contains(block) ? .dictated : nil
    }

    private mutating func readAgain(at time: Double) {
        guard mode.readsAfterPause, rereads < Self.rereadDelays.count else { return }
        rereadAt = time + Self.rereadDelays[rereads]
        rereads += 1
        state = .typing
    }

    public mutating func replyArrived(token: UInt64, reply: CorrectionReply?, at time: Double) -> [Action] {
        guard case .requesting(token, let block, let cursor, _) = state else { return [] }
        state = .idle
        // Sur demande, l'utilisateur a demandé : rien n'est écarté.
        let reply = reply.map { reply in
            mode.readsAfterPause ? CorrectionFilter.keep(reply, for: block) { !refused.contains($0, in: block) } : reply
        }
        guard let reply, reply.shouldCorrect else {
            settle(block.text, wordOpen: reply?.holdsLastWord ?? false)
            return []
        }
        let diff = CorrectionDiff(original: block.text, corrected: reply.corrected)
        // Une réponse qui ajoute un saut de ligne n'est jamais montrée.
        guard !diff.isEmpty, diff.keepsLineBreaks, !diff.isRewrite else {
            settle(block.text)
            return []
        }
        let suggestion = Suggestion(token: token, block: block, corrected: reply.corrected, diff: diff, cursorUTF16: cursor,
                                    described: reply.changes, holdsLastWord: reply.holdsLastWord)
        guard mode.readsAfterPause else { return apply(suggestion, swallowedAt: nil) }
        if mode == .automatic, let split = CorrectionAutomatic.split(suggestion, neverAlone: neverAlone),
           let covering = split.alone.diff.covering {
            // Le chemin de l'acceptation : une frappe annule avant le collage.
            let edit = covering.shifted(by: block.utf16Range.lowerBound)
            state = .correctingAlone(split.alone, rest: split.rest)
            return [.apply(token: token, edit: edit, expected: block, cursorAfter: Self.cursor(cursor, after: edit))]
        }
        // La carte s'affiche d'un coup ; les soulignements attendent leurs rectangles (`shown`).
        let onScreen = !mode.showsAfterPlacement
        state = .showing(suggestion, hidesAt: onScreen ? time + timing.cardLifetime : .infinity, onScreen: onScreen)
        return onScreen ? [.show(suggestion), arm(at: time)] : [.show(suggestion)]
    }

    /// La suggestion est à l'écran (soulignements placés, ou la carte à leur place, `asCard`) : le tap peut s'armer.
    public mutating func shown(token: UInt64, at time: Double, asCard: Bool) -> [Action] {
        guard case .showing(let suggestion, _, false) = state, suggestion.token == token else { return [] }
        state = .showing(suggestion, hidesAt: asCard ? time + timing.cardLifetime : .infinity, onScreen: true)
        return [arm(at: time)]
    }

    public mutating func requestFailed(token: UInt64) -> [Action] {
        guard case .requesting(token, _, _, _) = state else { return [] }
        state = .idle
        return []
    }

    /// L'app au premier plan a un autre mode : ce qui était en cours s'arrête, le nouveau mode s'applique.
    public mutating func setMode(_ mode: CorrectionMode) -> [Action] {
        guard mode != self.mode else { return [] }
        let actions = state == .suspended ? [] : leave()
        if state != .suspended { state = .idle }
        self.mode = mode
        return actions
    }

    /// Tab avalé par le tap (`swallowedAt`, même horloge), ou geste passif (nil).
    /// Sur demande, le geste passif lance la lecture du paragraphe.
    public mutating func acceptGesture(swallowedAt: Double?) -> [Action] {
        undoable = nil
        if !mode.readsAfterPause, swallowedAt == nil, state == .idle {
            lastToken += 1
            state = .reading(token: lastToken)
            return [.readField(token: lastToken)]
        }
        // Rien n'accepte une suggestion que l'on n'a pas vue, ni après une touche arrivée depuis la lecture.
        guard case .showing(let suggestion, _, true) = state, (lastKeyAt ?? readAt) <= readAt else {
            return replay(swallowedAt: swallowedAt)
        }
        armedUntil = swallowedAt ?? 0
        return [.disarm, .hide] + apply(suggestion, swallowedAt: swallowedAt)
    }

    /// Un Tab simple vu par l'observateur passif. S'il a atteint l'app (le tap ne l'a pas avalé), il a pu changer de
    /// champ : il annule une application en cours et la suggestion montrée, comme un changement de focus, sans lancer
    /// de lecture dans le champ d'arrivée. `swallowable` : un tap existe et ce n'est pas une répétition.
    public mutating func plainTab(at time: Double, swallowable: Bool) -> [Action] {
        guard ApplyCancelRule.plainTabReachedApp(at: time, swallowable: swallowable, armedUntil: armedUntil) else {
            return []
        }
        lastKeyAt = max(lastKeyAt ?? time, time)
        return focusChanged()
    }

    /// Échap : pendant une suggestion ou sa demande, on n'en veut pas pour ce paragraphe ; ailleurs (lecture,
    /// application…), une touche comme une autre.
    public mutating func escape(at time: Double) -> [Action] {
        switch state {
        case .showing, .requesting:
            lastKeyAt = max(lastKeyAt ?? time, time)
            return dismissGesture()
        default:
            return keystroke(at: time, kind: .neutral)
        }
    }

    /// Échap pendant une suggestion ou une demande : on n'en veut pas pour ce paragraphe.
    public mutating func dismissGesture() -> [Action] {
        guard case .showing(let suggestion, _, true) = state else { return setAside() }
        refused.remember(suggestion)
        return setAside() + [.ignored(suggestion)]
    }

    /// La ligne est réglée sans être refusée : impossible à placer, ou un de ses mots est à laisser tel quel.
    public mutating func setAside() -> [Action] {
        undoable = nil
        switch state {
        case .showing(let suggestion, _, _):
            settle(suggestion.block.text, wordOpen: suggestion.holdsLastWord)
            state = .idle
            armedUntil = 0
            return [.hide, .disarm]
        case .requesting(let token, let block, _, _):
            settle(block.text)
            state = .idle
            return [.cancelRequest(token: token)]
        default:
            return []
        }
    }

    public mutating func applyFinished(token: UInt64, outcome: ApplyOutcome, at time: Double) -> [Action] {
        if case .correctingAlone(let alone, let rest) = state, alone.token == token {
            return correctedAlone(alone, rest: rest, outcome: outcome, at: time)
        }
        guard case .applying(let suggestion, let swallowedAt) = state, suggestion.token == token else { return [] }
        state = .idle
        let replay = ApplyCancelRule.replaysSwallowedTab(after: outcome) ? replay(swallowedAt: swallowedAt) : []
        switch outcome {
        case .applied:
            settle(suggestion.corrected, wordOpen: suggestion.holdsLastWord)
            undoable = Undoable(origin: .accepted, suggestion: suggestion, appliedAt: time)
            guard !mode.readsAfterPause else { return [] }
            return [Self.flash(suggestion)]
        case .refused:
            settle(suggestion.block.text, wordOpen: suggestion.holdsLastWord)
            return [.copyFallback(suggestion.corrected)] + replay
        case .stale, .cancelled, .cancelledWithoutTab:
            return replay
        }
    }

    /// Dictée en cours, pause, réglage coupé : on arrête tout.
    /// Une dictée commence, ou la pause : ce qui est montré part sans compter comme ignoré.
    public mutating func suspend() -> [Action] {
        undoable = nil
        let actions = leave()
        state = .suspended
        return actions
    }

    /// Souffle vient de coller `text` : une dictée seule ne déclenche jamais de requête. Si l'on tape ensuite dans la même
    /// ligne, elle part en entier, dictée comprise.
    public mutating func dictated(_ text: String) {
        dictatedLines.remember(text)
    }

    /// Fin de la suspension.
    public mutating func resume(at time: Double) -> [Action] {
        guard state == .suspended else { return [] }
        state = .idle
        return []
    }

    /// ⌘Z, vu passivement. Première touche après un collage, dans le délai et le même champ : l'app a rendu le texte,
    /// le curseur d'avant le collage peut revenir. Après un collage automatique, le reste part sans compter comme
    /// ignoré et le paragraphe n'est pas redemandé ; après une acceptation, c'est une frappe. Sinon, une frappe.
    public mutating func undo(at time: Double) -> [Action] {
        guard state != .suspended, let undoable, time - undoable.appliedAt <= timing.undoWindow else {
            return keystroke(at: time, kind: .other)
        }
        let caret = Self.restoreCaret(undoable.suggestion)
        switch undoable.origin {
        case .accepted:
            // Annulée, la correction n'est pas reproposée telle quelle.
            settle(undoable.suggestion.block.text, wordOpen: undoable.suggestion.holdsLastWord)
            refused.remember(undoable.suggestion)
            return keystroke(at: time, kind: .other) + caret
        case .alone:
            lastKeyAt = max(lastKeyAt ?? time, time)
            self.undoable = nil
            let actions = leave()
            settle(undoable.suggestion.block.text, wordOpen: undoable.suggestion.holdsLastWord)
            refused.remember(undoable.suggestion)
            state = .idle
            return actions + caret + [.undoneAlone(undoable.suggestion)]
        }
    }

    // MARK: - Interne

    /// Le bail du tap, renouvelé tant que la suggestion est à l'écran.
    private mutating func arm(at time: Double) -> Action {
        armedUntil = time + timing.armLease
        return .arm(untilSeconds: armedUntil)
    }

    private mutating func correctedAlone(_ alone: Suggestion, rest: Suggestion?, outcome: ApplyOutcome,
                                         at time: Double) -> [Action] {
        state = .idle
        switch outcome {
        case .applied:
            settle(alone.corrected, wordOpen: alone.holdsLastWord)
            undoable = Undoable(origin: .alone, suggestion: alone, appliedAt: time)
            if let rest { state = .flashing(rest: rest, until: time + timing.flash) }
            return [Self.flash(alone)]
        case .refused:
            // Personne n'a rien demandé : rien ne part dans le presse-papier.
            settle(alone.block.text, wordOpen: alone.holdsLastWord)
            return []
        case .stale, .cancelled, .cancelledWithoutTab:
            return []
        }
    }

    /// Les mots corrigés, à leur place dans le champ après le collage ; seulement si le paragraphe corrigé y est
    /// encore tel quel.
    private static func flash(_ suggestion: Suggestion) -> Action {
        let start = suggestion.block.utf16Range.lowerBound
        let corrected = TextBlock(text: suggestion.corrected, utf16Range: start..<(start + suggestion.corrected.utf16.count))
        return .flash(ranges: suggestion.diff.highlights.map { ($0.lowerBound + start)..<($0.upperBound + start) },
                      in: corrected)
    }

    /// Le collage rendu par ⌘Z : la plage d'origine du remplacement couvrant, et le curseur d'avant le collage.
    private static func restoreCaret(_ suggestion: Suggestion) -> [Action] {
        guard let covering = suggestion.diff.covering else { return [] }
        return [.restoreCaretAfterUndo(token: suggestion.token, edit: covering.shifted(by: suggestion.block.utf16Range.lowerBound),
                                       expected: suggestion.block, cursorBefore: suggestion.cursorUTF16)]
    }

    /// Le remplacement couvrant, du premier au dernier changement, décalé dans le champ.
    private mutating func apply(_ suggestion: Suggestion, swallowedAt: Double?) -> [Action] {
        guard let covering = suggestion.diff.covering else { return replay(swallowedAt: swallowedAt) }
        let edit = covering.shifted(by: suggestion.block.utf16Range.lowerBound)
        state = .applying(suggestion, swallowedAt: swallowedAt)
        return [.apply(token: suggestion.token, edit: edit, expected: suggestion.block,
                       cursorAfter: Self.cursor(suggestion.cursorUTF16, after: edit))]
    }

    /// Ce qu'il faut défaire en quittant l'état courant. `keyAt` : instant d'une frappe qui provoque la sortie.
    /// Pendant une application, une frappe annule le collage ; le Tab avalé n'est rendu que si la frappe le précède
    /// (sinon il passerait après des touches tapées plus tard). Partir n'est pas refuser : la ligne sera redemandée
    /// dès que l'on y retape.
    private mutating func leave(keyAt: Double? = nil) -> [Action] {
        switch state {
        case .requesting(let token, _, _, _):
            return [.cancelRequest(token: token)]
        case .showing:
            armedUntil = 0
            return [.hide, .disarm]
        case .applying(let suggestion, let swallowedAt):
            let keyPrecedesTab = keyAt.map { key in swallowedAt.map { key <= $0 } ?? false } ?? false
            return [.cancelApply(token: suggestion.token)] + (keyPrecedesTab ? [.replayAcceptKey] : [])
        case .correctingAlone(let alone, _):
            return [.cancelApply(token: alone.token)]
        case .idle, .typing, .reading, .flashing, .suspended:
            return []
        }
    }

    /// Le Tab avalé n'est rendu que si aucune frappe n'a été vue après lui : sinon il arriverait après une lettre
    /// tapée plus tard. Le geste passif (nil) n'a rien avalé.
    private func replay(swallowedAt: Double?) -> [Action] {
        guard let swallowedAt else { return [] }
        if let lastKeyAt, lastKeyAt > swallowedAt { return [] }
        return [.replayAcceptKey]
    }

    /// `wordOpen` : le dernier mot n'a pas été regardé, une espace après lui suffit pour redemander la ligne.
    private mutating func settle(_ text: String, wordOpen: Bool = false) {
        let key = wordOpen ? Self.openKey(text) : Self.settledKey(text)
        settled.removeAll { $0 == key }
        settled.append(key)
        if settled.count > Self.maxSettled { settled.removeFirst() }
    }

    /// Une espace tapée au bout ne fait pas une nouvelle ligne.
    private static func settledKey(_ text: String) -> String {
        String(text.reversed().drop(while: \.isWhitespace).reversed())
    }

    /// La ligne au caractère près ; une ligne n'a jamais de saut de ligne, la clé ne se confond avec aucune autre.
    private static func openKey(_ text: String) -> String { text + "\n" }

    /// Curseur après le remplacement : décalé de l'écart de longueur s'il était après, en fin de remplacement s'il était dedans.
    static func cursor(_ cursor: Int, after edit: TextEdit) -> Int {
        let delta = edit.replacement.utf16.count - edit.utf16Range.count
        if cursor >= edit.utf16Range.upperBound { return cursor + delta }
        if cursor > edit.utf16Range.lowerBound { return edit.utf16Range.lowerBound + edit.replacement.utf16.count }
        return cursor
    }
}
