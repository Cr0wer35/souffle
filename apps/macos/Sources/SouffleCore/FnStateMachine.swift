/// Traduit les appuis sur fn en actions de dictée. Logique pure : aucune dépendance système,
/// les instants sont fournis par l'appelant (secondes, même horloge pour tous les appels).
///
/// - Maintien : la dictée démarre à l'appui, se termine au relâchement (push-to-talk).
/// - Appui court puis nouvel appui dans la fenêtre : mains libres ; l'appui suivant termine.
/// - Appui court isolé : la dictée démarrée par précaution est annulée.
/// - Une autre touche au début du maintien : un raccourci si fn est relâché aussitôt, sinon une touche effleurée.
///
/// `start` arrive dès l'appui (pour ouvrir la connexion tôt), `confirm` seulement quand l'appui est
/// sûr d'être une dictée : fn tenu au-delà d'un tap, ou mains libres verrouillé. Avant `confirm`,
/// l'appelant ne doit rien montrer ni rien envoyer.
public struct FnStateMachine: Sendable {
    public enum Action: Equatable, Sendable {
        /// Préparer la capture (dès l'appui, pour ouvrir la connexion au plus tôt), sans rien envoyer.
        case start
        /// L'appui est une vraie dictée (maintien au-delà d'un tap) : montrer et envoyer.
        case confirm
        /// Arrêter la capture et traiter ce qui a été dit.
        case finish
        /// Arrêter la capture et tout jeter.
        case cancel
        /// La capture en cours continue en mains libres.
        case lockHandsFree
    }

    public struct Timing: Sendable {
        /// En dessous, un appui est un « tap », pas un maintien.
        public var tapMaximum: Double
        /// Délai maximal entre la fin du premier tap et le second appui.
        public var doubleTapWindow: Double
        /// Une touche pressée avant ce délai après l'appui sur fn peut être un raccourci (Globe+E, fn+flèche) ou
        /// une touche effleurée : rien n'est jeté avant de savoir. Le doute dure autant après la dernière touche.
        public var chordWindow: Double

        public init(tapMaximum: Double = 0.25, doubleTapWindow: Double = 0.35, chordWindow: Double = 1.0) {
            self.tapMaximum = tapMaximum
            self.doubleTapWindow = doubleTapWindow
            self.chordWindow = chordWindow
        }
    }

    /// D'autres touches pressées au début du maintien : raccourci, ou touche effleurée ?
    struct Doubt: Equatable {
        var lastKey: Double
        var keys = 1
    }

    /// Autant de touches à la suite, fn tenu : un raccourci répété (fn+Suppr, fn+flèches), personne ne dicte.
    private static let keysOfAShortcut = 3

    enum State: Equatable {
        case idle
        case pressed(since: Double, confirmed: Bool, doubt: Doubt?)
        case awaitingSecondTap(releasedAt: Double)
        case handsFree
        /// Mains libres terminé par un appui : on ignore le relâchement qui suit.
        case awaitingRelease
    }

    private(set) var state: State = .idle
    private let timing: Timing

    public init(timing: Timing = Timing()) {
        self.timing = timing
    }

    /// Vrai tant que le temps fait évoluer l'état (maintien à confirmer, second tap attendu) :
    /// l'appelant doit alors appeler `tick` régulièrement.
    public var needsTick: Bool {
        switch state {
        case .pressed(_, let confirmed, _): !confirmed
        case .awaitingSecondTap: true
        case .idle, .handsFree, .awaitingRelease: false
        }
    }

    /// Une capture est en cours (quel que soit le mode).
    public var isCapturing: Bool {
        switch state {
        case .pressed, .awaitingSecondTap, .handsFree: true
        case .idle, .awaitingRelease: false
        }
    }

    public mutating func fnDown(at time: Double) -> [Action] {
        switch state {
        case .idle:
            state = .pressed(since: time, confirmed: false, doubt: nil)
            return [.start]
        case .awaitingSecondTap(let releasedAt):
            if time - releasedAt <= timing.doubleTapWindow {
                state = .handsFree
                return [.confirm, .lockHandsFree]
            }
            // Fenêtre dépassée sans tick : le premier tap est perdu, ce nouvel appui est un départ.
            state = .pressed(since: time, confirmed: false, doubt: nil)
            return [.cancel, .start]
        case .handsFree:
            state = .awaitingRelease
            return [.finish]
        case .pressed, .awaitingRelease:
            return [] // appui en double, déjà pris en compte
        }
    }

    public mutating func fnUp(at time: Double) -> [Action] {
        switch state {
        case .pressed(_, _, let doubt?) where time - doubt.lastKey < timing.chordWindow:
            state = .idle
            return [.cancel]
        case .pressed(let since, let confirmed, _):
            if !confirmed, time - since < timing.tapMaximum {
                state = .awaitingSecondTap(releasedAt: time)
                return []
            }
            state = .idle
            return confirmed ? [.finish] : [.confirm, .finish]
        case .awaitingRelease:
            state = .idle
            return []
        case .idle, .awaitingSecondTap, .handsFree:
            return [] // relâchement du second tap (mains libres) ou sans appui connu
        }
    }

    /// Une autre touche est pressée. fn tenu depuis moins de `chordWindow` : un raccourci (fn+Suppr, Globe+E) ou une
    /// touche effleurée. C'est la suite qui le dit : fn relâché dans la foulée ou touches répétées, on jette ; fn
    /// toujours tenu, c'était une dictée et tout ce qui a été dit est gardé.
    /// Juste après un tap : l'utilisateur tape, il ne fait pas de double appui.
    /// Dictée en cours depuis plus longtemps, ou mains libres : une frappe ne jette rien.
    public mutating func otherKeyPressed(at time: Double) -> [Action] {
        switch state {
        case .pressed(let since, let confirmed, var doubt?) where time - doubt.lastKey < timing.chordWindow:
            doubt.keys += 1
            doubt.lastKey = time
            state = doubt.keys < Self.keysOfAShortcut ? .pressed(since: since, confirmed: confirmed, doubt: doubt) : .awaitingRelease
            return doubt.keys < Self.keysOfAShortcut ? [] : [.cancel]
        case .pressed(let since, let confirmed, nil) where time - since < timing.chordWindow:
            state = .pressed(since: since, confirmed: confirmed, doubt: Doubt(lastKey: time))
            return []
        case .pressed:
            return []
        case .awaitingSecondTap:
            state = .idle
            return [.cancel]
        case .idle, .handsFree, .awaitingRelease:
            return []
        }
    }

    /// Confirme un maintien qui dépasse un tap, fait expirer l'attente d'un second tap.
    public mutating func tick(at time: Double) -> [Action] {
        switch state {
        case .pressed(_, _, let doubt?) where time - doubt.lastKey < timing.chordWindow:
            return []
        case .pressed(let since, false, _) where time - since >= timing.tapMaximum:
            state = .pressed(since: since, confirmed: true, doubt: nil)
            return [.confirm]
        case .awaitingSecondTap(let releasedAt) where time - releasedAt > timing.doubleTapWindow:
            state = .idle
            return [.cancel]
        default:
            return []
        }
    }

    /// Le suivi de fn s'arrête (permission retirée, arrêt de l'app) : toute capture en cours est annulée.
    public mutating func reset() -> [Action] {
        let wasCapturing = isCapturing
        state = .idle
        return wasCapturing ? [.cancel] : []
    }
}
