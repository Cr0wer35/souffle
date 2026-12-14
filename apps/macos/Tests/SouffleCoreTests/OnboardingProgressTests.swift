import SouffleCore
import Testing

@Suite("OnboardingProgress")
struct OnboardingProgressTests {
    private static let ownKeys = ServiceAccess.ownKeys(transcription: "sk", anthropic: "sk-ant")
    private static let session = ServiceAccess.souffle(session: "s")

    private func progress(_ access: ServiceAccess, microphone: Bool = true, accessibility: Bool = true,
                          completed: Bool) -> OnboardingProgress {
        OnboardingProgress(access: access, microphoneGranted: microphone, accessibilityGranted: accessibility, completed: completed)
    }

    /// Ceux qui ont déjà leurs clés : l'arrivée des nouvelles étapes ne doit jamais leur rouvrir la configuration.
    @Test("People who already have their keys never see the onboarding again", arguments: [true, false])
    func existingUsers(completed: Bool) {
        #expect(!progress(Self.ownKeys, completed: completed).isNeeded)
    }

    @Test("Someone signed in who finished it does not see it again either")
    func signedIn() {
        #expect(!progress(Self.session, completed: true).isNeeded)
    }

    @Test("It opens for a new user, for one who stopped halfway, and when something is missing")
    func needed() {
        #expect(progress(.missing, microphone: false, accessibility: false, completed: false).isNeeded)
        #expect(progress(Self.session, completed: false).isNeeded)
        #expect(progress(.missing, completed: true).isNeeded)
        #expect(progress(Self.ownKeys, microphone: false, completed: true).isNeeded)
        #expect(progress(Self.ownKeys, accessibility: false, completed: true).isNeeded)
    }

    @Test("It opens on the first thing left to do")
    func firstPending() {
        #expect(progress(.missing, microphone: false, accessibility: false, completed: false).firstPendingStep == .signIn)
        #expect(progress(Self.session, microphone: false, accessibility: false, completed: false).firstPendingStep == .microphone)
        #expect(progress(Self.session, accessibility: false, completed: false).firstPendingStep == .accessibility)
        #expect(progress(Self.session, completed: false).firstPendingStep == .dictationKey)
        #expect(progress(Self.session, completed: true).firstPendingStep == .tryIt)
    }

    @Test("The first time, every step follows the other, up to the end")
    func walkthrough() {
        let new = progress(Self.session, completed: false)
        var steps = [OnboardingStep.signIn]
        while let next = new.step(after: steps[steps.count - 1]) { steps.append(next) }
        #expect(steps == [.signIn, .microphone, .accessibility, .dictationKey, .tryIt, .done])
    }

    /// Une permission perdue après une mise à jour : la redonner suffit, sans revoir le reste.
    @Test("Once finished, repairing one thing goes to what is still missing, then closes")
    func repair() {
        #expect(progress(Self.ownKeys, completed: true).step(after: .accessibility) == nil)
        #expect(progress(Self.ownKeys, accessibility: false, completed: true).step(after: .microphone) == .accessibility)
        #expect(progress(Self.session, completed: true).step(after: .signIn) == nil)
    }

    /// Vu sur les maquettes le 14/12 : le micro coché seul, au milieu d'étapes passées sans coche.
    @Test("Ticks follow the steps: all of them behind, none ahead", arguments: OnboardingStep.allCases)
    func ticksFollowTheSteps(reached: OnboardingStep) {
        let ready = progress(Self.session, completed: false)
        for step in OnboardingStep.allCases where step != reached {
            #expect(ready.isDone(step, reached: reached) == (step.rawValue < reached.rawValue), "\(step) at \(reached)")
        }
    }

    @Test("The current step is ticked as soon as it is settled, a missing permission never is")
    func done() {
        let new = progress(Self.session, accessibility: false, completed: false)
        #expect(new.isDone(.signIn, reached: .signIn))
        #expect(!new.isDone(.accessibility, reached: .done))
        #expect(!new.isDone(.dictationKey, reached: .dictationKey))
        #expect(!new.isDone(.done, reached: .done))
    }
}
