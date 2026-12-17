import AppKit
import AVFoundation
import Observation
import SouffleCore
import SwiftUI

/// État de l'onboarding. Les permissions sont relues chaque seconde : pas besoin de relancer l'app.
@MainActor
@Observable
final class OnboardingModel {
    typealias Step = OnboardingStep

    private static let completedKey = "onboardingCompleted"

    private(set) var step: Step = .signIn {
        didSet {
            if step.rawValue > reached.rawValue { reached = step }
            if step != oldValue { buttonsChangedAt = .now }
        }
    }
    /// La plus loin déjà ouverte : on revient en arrière quand on veut, on n'avance qu'une étape faite.
    private(set) var reached: Step = .signIn
    /// Les boutons viennent de changer sous la souris. Un clic de trop ne doit ni passer l'étape qui arrive, ni allumer la
    /// correction, dont le bouton prend la place de « Continuer ».
    @ObservationIgnored private var buttonsChangedAt: ContinuousClock.Instant?
    private static let settleTime: Duration = .milliseconds(600)
    private var buttonsAreSettled: Bool { buttonsChangedAt.map { $0.duration(to: .now) > Self.settleTime } ?? true }
    /// Ce qui est réglé, relu chaque seconde tant que la fenêtre est ouverte.
    private var progress = OnboardingProgress(access: .missing, microphoneGranted: false, accessibilityGranted: false, completed: false)
    var microphoneGranted: Bool { isDone(.microphone) }
    var accessibilityGranted: Bool { isDone(.accessibility) }
    /// Sur une image, les permissions de ce Mac ne comptent pas.
    @ObservationIgnored private var isSample = false
    /// Le compte, partagé avec Réglages › Compte.
    let account: AccountModel
    /// Ce que la première dictée a écrit.
    var spokenText = ""
    var hasSpoken: Bool { !spokenText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    /// Le texte à changer à la voix.
    static let rewriteSample = "Salut Claire, je t’écris pour te dire que finalement je ne vais pas pouvoir venir à la réunion de demain parce que j’ai un empêchement, est-ce qu’on peut la décaler à jeudi ?"
    var rewriteText = OnboardingModel.rewriteSample
    private var rewrote = false
    var rewrite: RewriteTrial { RewriteTrial(sample: Self.rewriteSample, text: rewriteText, rewrote: rewrote) }
    /// Sans mise en forme, aucune consigne dite sur un texte n'est suivie.
    var rewritingIsOff: Bool { !isSample && !Preferences.formatsWithClaude }
    /// La correction en direct est allumée : à l'ouverture, ou par son étape.
    private(set) var correctionIsOn = false
    /// L'allume tout de suite, sans relancer l'app.
    @ObservationIgnored var onTurnOnCorrection: () -> Void = {}
    var dictationKey = Preferences.dictationKey {
        didSet {
            Preferences.dictationKey = dictationKey
            macDictationConflicts = MacKeyboardConflicts.macDictationStarts(with: dictationKey)
        }
    }
    /// fn déclenche aussi une action macOS.
    private(set) var globeKeyHasAction = MacKeyboardConflicts.globeKeyHasAction
    /// La Dictée de macOS part avec la même touche.
    private(set) var macDictationConflicts = false
    /// Vrai quand l'Accessibilité a été demandée il y a plusieurs secondes sans prendre effet.
    var showAccessibilityRepair = false
    @ObservationIgnored private var accessibilityRequestedAt: Date?
    private static let repairDelay: TimeInterval = 8

    /// « Comment avez-vous connu Souffle ? », à la dernière étape, une fois connecté.
    private(set) var heardFrom: HeardFrom.Source?
    /// Les mots d'« Autre », coupés à ce que le serveur accepte.
    var heardFromWords = "" {
        didSet {
            let kept = HeardFrom.clamped(heardFromWords)
            if kept != heardFromWords { heardFromWords = kept }
        }
    }
    /// La dernière réponse partie : la même ne repart pas.
    @ObservationIgnored private var heardFromSent: HeardFrom?

    /// L'étape ouverte seule, depuis « À découvrir ».
    private var onlyStep: Step?
    /// Celle qui attend qu'il ne manque plus rien.
    @ObservationIgnored private var requestedStep: Step?
    /// Le bouton qui quitte l'étape.
    var leaveTitle: String { step == onlyStep ? "Terminer" : "Continuer" }

    /// Dernière étape validée, pour l'animation de réussite.
    var lastCompleted: Step?

    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored var onFinish: () -> Void = {}

    init(account: AccountModel) {
        self.account = account
    }

    static var isNeeded: Bool { currentProgress(access: Credentials.access).isNeeded }

    private static func currentProgress(access: ServiceAccess) -> OnboardingProgress {
        OnboardingProgress(access: access,
                           microphoneGranted: AVCaptureDevice.authorizationStatus(for: .audio) == .authorized,
                           accessibilityGranted: Permissions.isAccessibilityTrusted,
                           completed: UserDefaults.standard.bool(forKey: completedKey))
    }

    func isDone(_ step: Step) -> Bool { progress.isDone(step, reached: reached) }

    func open(_ step: Step) {
        if step.rawValue <= reached.rawValue { self.step = step }
    }

    /// Une étape pour le rendu des écrans : tout ce qui est avant elle est fait.
    func showForRendering(_ step: Step, signedIn: Bool = false) {
        isSample = true
        progress = OnboardingProgress(access: step == .signIn && !signedIn ? .missing : .souffle(session: ""),
                                      microphoneGranted: step.rawValue > Step.microphone.rawValue,
                                      accessibilityGranted: step.rawValue > Step.accessibility.rawValue, completed: false)
        (self.step, reached) = (step, step)
    }

    /// Met l'écran dans son état réel avant de l'afficher (permissions, première étape à faire), sans rien
    /// animer : à l'ouverture, rien ne glisse ni ne rebondit. Seuls les changements faits ensuite sont animés.
    ///
    /// `only` : une étape d'essai ouverte seule ; sans compte ou sans permission, ce qui manque passe d'abord.
    /// Une première configuration pas finie continue depuis elle, jusqu'au bout.
    func prepareForDisplay(only: Step? = nil) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            progress = Self.currentProgress(access: Credentials.access)
            reached = progress.firstPendingStep
            step = reached
            (requestedStep, onlyStep) = (only, nil)
            openRequestedStep()
            dictationKey = Preferences.dictationKey
            correctionIsOn = Preferences.liveCorrectionEnabled
            spokenText = ""
            putSampleBack()
            lastCompleted = nil
            showAccessibilityRepair = false
        }
    }

    /// L'étape demandée, dès qu'il ne manque plus rien ; faux s'il n'y en a pas.
    @discardableResult
    private func openRequestedStep() -> Bool {
        guard let requestedStep, !progress.isMissingSomething else { return false }
        self.requestedStep = nil
        if !progress.isNeeded { (onlyStep, reached) = (requestedStep, .done) }
        step = requestedStep
        return true
    }

    /// Ouverte sur une seule étape, alors que le compte ou une permission a disparu depuis.
    var hasLostSomething: Bool {
        onlyStep != nil && Self.currentProgress(access: Credentials.access).isMissingSomething
    }

    /// Une dictée vient de réécrire un texte sélectionné.
    func rewroteByVoice() {
        if step == .rewrite { rewrote = true }
    }

    func putSampleBack() {
        (rewriteText, rewrote) = (Self.rewriteSample, false)
    }

    func startPolling() {
        refresh()
        pollTask?.cancel()
        pollTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                self?.refresh()
            }
        }
    }

    func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }

    func requestMicrophone() {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] _ in
                Task { @MainActor in self?.refresh() }
            }
        case .denied, .restricted:
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!)
        default:
            refresh()
        }
    }

    func requestAccessibility() {
        accessibilityRequestedAt = Date()
        Permissions.requestAccessibility()
    }

    func repairAccessibility() {
        accessibilityRequestedAt = Date()
        showAccessibilityRepair = false
        Permissions.repairAccessibility()
    }

    func turnOnCorrection() {
        guard !isSample, buttonsAreSettled else { return }
        onTurnOnCorrection()
        correctionIsOn = Preferences.liveCorrectionEnabled
        buttonsChangedAt = .now
    }

    /// `pressed` : l'étape du bouton. Celle qui s'efface reçoit encore les clics : son deuxième ne compte pas.
    func next(from pressed: Step) {
        guard pressed == step, buttonsAreSettled, progress.mayLeave(pressed) else { return }
        if openRequestedStep() { return }
        guard pressed != onlyStep else {
            stopPolling()
            return onFinish()
        }
        if let following = progress.step(after: step) {
            step = following
        } else {
            finish()
        }
    }

    var asksHeardFrom: Bool {
        guard case .signedIn = account.phase else { return false }
        return true
    }

    /// Une réponse part dès qu'elle est choisie ; « Autre » attend ses mots (Entrée, ou « Commencer »).
    func choose(_ source: HeardFrom.Source) {
        heardFrom = source
        if source != .other { tell(HeardFrom(source)) }
    }

    func sendHeardFromWords() {
        guard heardFrom == .other else { return }
        tell(HeardFrom(.other, detail: heardFromWords))
    }

    private func tell(_ answer: HeardFrom) {
        guard !isSample, asksHeardFrom, answer != heardFromSent else { return }
        heardFromSent = answer
        account.tell(answer)
    }

    /// Pour le rendu des écrans : les deux avertissements de la touche, le pire cas.
    func showKeyConflictsForRendering(_ shown: Bool) {
        (globeKeyHasAction, macDictationConflicts) = (shown, shown)
    }

    /// Pour le rendu des écrans : le texte changé, réécrit ou non.
    func showRewriteForRendering(_ text: String, rewrote: Bool) {
        (rewriteText, self.rewrote) = (text, rewrote)
    }

    /// Pour le rendu des écrans : la correction allumée ou non, sans rien écrire dans les réglages.
    func showCorrectionForRendering(on: Bool) {
        correctionIsOn = on
    }

    /// Pour le rendu des écrans : une réponse choisie, sans rien envoyer.
    func showHeardFromForRendering(_ source: HeardFrom.Source?, words: String = "") {
        (heardFrom, heardFromWords) = (source, words)
    }

    /// Sans compte, aucune dictée ne partirait : retour à la première étape.
    func finish() {
        guard Credentials.access.isReady else {
            step = .signIn
            return
        }
        sendHeardFromWords()
        UserDefaults.standard.set(true, forKey: Self.completedKey)
        LaunchAtLogin.turnOnOnce()
        stopPolling()
        onFinish()
    }

    private func refresh() {
        guard !isSample else { return }
        let before = progress
        // N'affecter que ce qui change : @Observable notifie même à valeur égale,
        // et l'onboarding entier se redessinait chaque seconde.
        let current = Self.currentProgress(access: Credentials.loadedAccess)
        let globe = MacKeyboardConflicts.globeKeyHasAction
        let macDictation = MacKeyboardConflicts.macDictationStarts(with: dictationKey)
        if current != progress { progress = current }
        if globe != globeKeyHasAction { globeKeyHasAction = globe }
        if macDictation != macDictationConflicts { macDictationConflicts = macDictation }

        let needsRepair = !accessibilityGranted
            && (accessibilityRequestedAt.map { Date().timeIntervalSince($0) > Self.repairDelay } ?? false)
        if needsRepair != showAccessibilityRepair { showAccessibilityRepair = needsRepair }

        // La connexion ou une permission vient d'être obtenue sur l'étape affichée : on célèbre puis on avance seul.
        // Les étapes qui ne règlent rien ne changent pas ici : seul « Continuer » les passe.
        if !before.isDone(step, reached: reached), isDone(step) { completeAndAdvance(step) }
    }

    private func completeAndAdvance(_ completed: Step) {
        lastCompleted = completed
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(900))
            self?.next(from: completed)
        }
    }
}

extension OnboardingStep {
    var title: String {
        switch self {
        case .signIn: "Compte"
        case .microphone: "Micro"
        case .accessibility: "Accessibilité"
        case .speak: "Parler"
        case .rewrite: "Réécrire"
        case .correct: "Corriger"
        case .done: "C’est prêt"
        }
    }

    var subtitle: String {
        switch self {
        case .signIn: "Un lien par e-mail"
        case .microphone: "Pour entendre votre voix"
        case .accessibility: "Pour écrire partout"
        case .speak: "Votre voix, en texte"
        case .rewrite: "Plus court, plus poli…"
        case .correct: "Même quand vous tapez"
        case .done: "Et la suite"
        }
    }
}

extension OnboardingStep.Chapter {
    /// nil : la dernière étape se passe de titre.
    var title: String? {
        switch self {
        case .install: "Installer"
        case .discover: "Essayer"
        case .ready: nil
        }
    }
}
