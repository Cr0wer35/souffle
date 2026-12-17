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
        didSet { if step.rawValue > reached.rawValue { reached = step } }
    }
    /// La plus loin déjà ouverte : on revient en arrière quand on veut, on n'avance qu'une étape faite.
    private(set) var reached: Step = .signIn
    /// Ce qui est réglé, relu chaque seconde tant que la fenêtre est ouverte.
    private var progress = OnboardingProgress(access: .missing, microphoneGranted: false, accessibilityGranted: false, completed: false)
    var microphoneGranted: Bool { isDone(.microphone) }
    var accessibilityGranted: Bool { isDone(.accessibility) }
    /// Sur une image, les permissions de ce Mac ne comptent pas.
    @ObservationIgnored private var isSample = false
    /// Le compte, partagé avec Réglages › Compte.
    let account: AccountModel
    /// Qui avait ses deux clés répond d'abord à ceci, à la place de la première étape.
    let retirement = KeysRetirement()
    /// Les clés de l'utilisateur, demandées à la première étape tant que Souffle n'a pas de serveur.
    let keys: APIKeysForm
    /// Faux tant que Souffle n'a pas de serveur. Le rendu des écrans pose les deux cas.
    @ObservationIgnored var offersAccount = SouffleServer.isAvailable
    var tryText = ""
    var dictationKey = Preferences.dictationKey {
        didSet { Preferences.dictationKey = dictationKey }
    }
    /// fn déclenche aussi une action macOS.
    private(set) var globeKeyHasAction = MacKeyboardConflicts.globeKeyHasAction
    private(set) var macDictationEnabled = MacKeyboardConflicts.macDictationEnabled
    /// Vrai quand l'Accessibilité a été demandée il y a plusieurs secondes sans prendre effet.
    var showAccessibilityRepair = false
    @ObservationIgnored private var accessibilityRequestedAt: Date?
    private static let repairDelay: TimeInterval = 8

    /// « Comment avez-vous connu Souffle ? », à la dernière étape, avec un compte seulement (sans compte, pas de serveur).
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

    /// Dernière étape validée, pour l'animation de réussite.
    var lastCompleted: Step?

    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored var onFinish: () -> Void = {}
    /// « Pas maintenant » : la fenêtre se ferme, rien n'est réglé.
    @ObservationIgnored var onLater: () -> Void = {}

    init(account: AccountModel, keys: APIKeysForm) {
        self.account = account
        self.keys = keys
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
    func prepareForDisplay() {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            progress = Self.currentProgress(access: Credentials.access)
            retirement.refresh()
            reached = progress.firstPendingStep
            step = reached
            dictationKey = Preferences.dictationKey
            lastCompleted = nil
            showAccessibilityRepair = false
        }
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

    func next() {
        if let following = progress.step(after: step) {
            step = following
        } else {
            finish()
        }
    }

    /// « Continuer avec mon compte ». Qui avait ses clés dictait déjà : il ne lui est demandé que ce qui manque, la connexion
    /// d'abord.
    func acceptRetiredKeys() {
        retirement.accept()
        UserDefaults.standard.set(true, forKey: Self.completedKey)
        progress = Self.currentProgress(access: Credentials.access)
        if isDone(.signIn) { next() }
    }

    var asksHeardFrom: Bool {
        guard offersAccount, case .signedIn = account.phase else { return false }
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

    /// Pour le rendu des écrans : une réponse choisie, sans rien envoyer.
    func showHeardFromForRendering(_ source: HeardFrom.Source?, words: String = "") {
        (heardFrom, heardFromWords) = (source, words)
    }

    /// Sans compte ni clés, aucune dictée ne partirait : retour à la première étape.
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
        let macDictation = MacKeyboardConflicts.macDictationEnabled
        if current != progress { progress = current }
        retirement.refresh()
        if globe != globeKeyHasAction { globeKeyHasAction = globe }
        if macDictation != macDictationEnabled { macDictationEnabled = macDictation }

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
            guard let self, self.step == completed else { return }
            self.next()
        }
    }
}

extension OnboardingStep {
    func title(offersAccount: Bool) -> String {
        switch self {
        case .signIn: offersAccount ? "Compte" : "Clés API"
        case .microphone: "Micro"
        case .accessibility: "Accessibilité"
        case .dictationKey: "Touche"
        case .tryIt: "Essai"
        case .done: "C’est prêt"
        }
    }

    func subtitle(dictationKey: DictationKey, offersAccount: Bool) -> String {
        switch self {
        case .signIn: offersAccount ? "Un lien par e-mail" : "ElevenLabs et Anthropic"
        case .microphone: "Pour entendre votre voix"
        case .accessibility: "Pour écrire partout"
        case .dictationKey: "À maintenir pour parler"
        case .tryIt: "Maintenez \(dictationKey.label), parlez"
        case .done: "Pour aller plus loin"
        }
    }
}
