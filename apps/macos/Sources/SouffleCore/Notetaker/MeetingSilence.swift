/// Une réunion oubliée : après un long silence, Souffle demande si elle est terminée ; sans réponse, il l'arrête, si on l'y
/// autorise. Pur : le temps est donné en secondes monotones, jamais lu ici.
public struct MeetingSilence: Sendable {
    public struct Timing: Sendable {
        public var askAfter: Double
        public var answerWithin: Double
        /// Après « Continuer » : le temps laissé avant de redemander, si personne ne reparle.
        public var leaveAloneFor: Double

        public init(askAfter: Double = 180, answerWithin: Double = 300, leaveAloneFor: Double = 900) {
            (self.askAfter, self.answerWithin, self.leaveAloneFor) = (askAfter, answerWithin, leaveAloneFor)
        }
    }

    public enum Action: Equatable, Sendable {
        /// `stopsAlone` : sans réponse, la réunion s'arrêtera ; la carte le dit.
        case ask(stopsAlone: Bool)
        case withdraw
        case stop
    }

    private let timing: Timing
    private var askAt: Double
    private var question: (askedAt: Double, stopsAlone: Bool)?

    public init(at seconds: Double, timing: Timing = Timing()) {
        self.timing = timing
        askAt = seconds + timing.askAfter
    }

    /// Un mot entendu, une note tapée.
    public mutating func activity(at seconds: Double) -> Action? {
        askAt = seconds + timing.askAfter
        guard question != nil else { return nil }
        question = nil
        return .withdraw
    }

    /// « Continuer ».
    public mutating func keepRecording(at seconds: Double) {
        question = nil
        askAt = seconds + timing.leaveAloneFor
    }

    /// `mayStop` : rien ne dit que la réunion dure encore. Jamais d'arrêt que la carte n'a pas annoncé.
    public mutating func tick(at seconds: Double, mayStop: Bool) -> Action? {
        guard let question else {
            guard seconds >= askAt else { return nil }
            self.question = (seconds, mayStop)
            return .ask(stopsAlone: mayStop)
        }
        guard question.stopsAlone, mayStop, seconds - question.askedAt >= timing.answerWithin else { return nil }
        return .stop
    }
}
