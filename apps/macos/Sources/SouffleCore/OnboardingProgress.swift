/// Les étapes de la configuration guidée, dans l'ordre.
public enum OnboardingStep: Int, CaseIterable, Sendable {
    case signIn, microphone, accessibility, speak, rewrite, correct, done

    /// D'abord installer, puis essayer ; la dernière étape est à part.
    public enum Chapter: CaseIterable, Sendable {
        case install, discover, ready

        public var steps: [OnboardingStep] { OnboardingStep.allCases.filter { $0.chapter == self } }
    }

    public var chapter: Chapter {
        switch self {
        case .signIn, .microphone, .accessibility: .install
        case .speak, .rewrite, .correct: .discover
        case .done: .ready
        }
    }
}

/// Où en est la configuration guidée : s'il faut l'ouvrir, où, et ce qui vient après chaque étape.
public struct OnboardingProgress: Equatable, Sendable {
    private let access: ServiceAccess
    private let microphoneGranted: Bool
    private let accessibilityGranted: Bool
    /// Déjà allée une fois jusqu'au bout sur ce Mac.
    private let completed: Bool

    public init(access: ServiceAccess, microphoneGranted: Bool, accessibilityGranted: Bool, completed: Bool) {
        self.access = access
        self.microphoneGranted = microphoneGranted
        self.accessibilityGranted = accessibilityGranted
        self.completed = completed
    }

    /// Il manque un compte ou une permission : rien ne peut s'essayer.
    public var isMissingSomething: Bool { firstMissing != nil }

    /// Il manque de quoi dicter, ou un nouvel utilisateur ne l'a pas finie.
    public var isNeeded: Bool { isMissingSomething || !completed }

    /// Rouvrir la configuration ne refait pas ce qui est déjà réglé.
    public var firstPendingStep: OnboardingStep {
        firstMissing ?? .speak
    }

    /// L'étape suivante ; nil quand il n'y a plus qu'à fermer. Une fois la configuration finie, elle ne se rouvre que
    /// pour réparer : on passe à ce qui manque encore, sans revoir le reste.
    public func step(after step: OnboardingStep) -> OnboardingStep? {
        completed ? firstMissing : OnboardingStep(rawValue: step.rawValue + 1)
    }

    /// On ne quitte pas une étape dont dépend la dictée sans l'avoir réglée : un double clic sur « Continuer » passait le
    /// micro sans le demander (17/12).
    public func mayLeave(_ step: OnboardingStep) -> Bool {
        switch step {
        case .signIn: access.isReady
        case .microphone: microphoneGranted
        case .accessibility: accessibilityGranted
        case .speak, .rewrite, .correct, .done: true
        }
    }

    /// Cochée : réglée, ou passée pour celles qui ne règlent rien d'obligatoire. Les coches suivent l'ordre des étapes :
    /// une permission déjà donnée ne coche pas la sienne avant qu'on y arrive. `reached` : la plus loin déjà ouverte.
    public func isDone(_ step: OnboardingStep, reached: OnboardingStep) -> Bool {
        guard step.rawValue <= reached.rawValue else { return false }
        return switch step {
        case .signIn: access.isReady
        case .microphone: microphoneGranted
        case .accessibility: accessibilityGranted
        case .speak, .rewrite, .correct: reached.rawValue > step.rawValue
        case .done: false
        }
    }

    private var firstMissing: OnboardingStep? {
        if !access.isReady { return .signIn }
        if !microphoneGranted { return .microphone }
        if !accessibilityGranted { return .accessibility }
        return nil
    }
}
