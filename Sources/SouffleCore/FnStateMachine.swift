/// Traduit les appuis sur fn en actions de dictée. Logique pure : aucune dépendance système,
/// les instants sont fournis par l'appelant (secondes, même horloge pour tous les appels).
///
/// - Maintien : la dictée démarre à l'appui, se termine au relâchement (push-to-talk).
/// - Appui court puis nouvel appui dans la fenêtre : mains libres ; l'appui suivant termine.
/// - Appui court isolé : la dictée démarrée par précaution est annulée.
public struct FnStateMachine: Sendable {
    public enum Action: Equatable, Sendable {
        /// Démarrer la capture (dès l'appui, pour ouvrir la connexion au plus tôt).
        case start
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

        public init(tapMaximum: Double = 0.25, doubleTapWindow: Double = 0.35) {
            self.tapMaximum = tapMaximum
            self.doubleTapWindow = doubleTapWindow
        }
    }

    enum State: Equatable {
        case idle
        case pressed(since: Double)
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

    /// Vrai tant qu'un second tap est attendu : l'appelant doit alors appeler `tick` régulièrement.
    public var isAwaitingSecondTap: Bool {
        if case .awaitingSecondTap = state { return true }
        return false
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
            state = .pressed(since: time)
            return [.start]
        case .awaitingSecondTap(let releasedAt):
            if time - releasedAt <= timing.doubleTapWindow {
                state = .handsFree
                return [.lockHandsFree]
            }
            // Fenêtre dépassée sans tick : le premier tap est perdu, ce nouvel appui est un départ.
            state = .pressed(since: time)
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
        case .pressed(let since):
            if time - since < timing.tapMaximum {
                state = .awaitingSecondTap(releasedAt: time)
                return []
            }
            state = .idle
            return [.finish]
        case .awaitingRelease:
            state = .idle
            return []
        case .idle, .awaitingSecondTap, .handsFree:
            return [] // relâchement du second tap (mains libres) ou sans appui connu
        }
    }

    /// Une autre touche est pressée. fn tenu : c'est un modificateur (fn+Suppr, fn+flèche), pas un appui
    /// pour Souffle. Juste après un tap : l'utilisateur tape, il ne fait pas de double appui.
    /// En mains libres, taper au clavier ne change rien.
    public mutating func otherKeyPressed() -> [Action] {
        switch state {
        case .pressed:
            state = .awaitingRelease
            return [.cancel]
        case .awaitingSecondTap:
            state = .idle
            return [.cancel]
        case .idle, .handsFree, .awaitingRelease:
            return []
        }
    }

    /// Fait expirer l'attente d'un second tap.
    public mutating func tick(at time: Double) -> [Action] {
        guard case .awaitingSecondTap(let releasedAt) = state, time - releasedAt > timing.doubleTapWindow else {
            return []
        }
        state = .idle
        return [.cancel]
    }

    /// Le suivi de fn s'arrête (permission retirée, arrêt de l'app) : toute capture en cours est annulée.
    public mutating func reset() -> [Action] {
        let wasCapturing = isCapturing
        state = .idle
        return wasCapturing ? [.cancel] : []
    }
}
