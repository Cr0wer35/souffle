import AppKit
import AVFoundation
import Observation
import SouffleCore

/// État de l'onboarding. Les permissions sont relues chaque seconde : pas besoin de relancer l'app.
@MainActor
@Observable
final class OnboardingModel {
    enum Step: Int, CaseIterable {
        case microphone, accessibility, keys, tryIt

        var title: String {
            switch self {
            case .microphone: "Micro"
            case .accessibility: "Accessibilité"
            case .keys: "Clés API"
            case .tryIt: "Essai"
            }
        }

        var subtitle: String {
            switch self {
            case .microphone: "Pour entendre votre voix"
            case .accessibility: "Pour écrire partout"
            case .keys: "Transcription et mise en forme"
            case .tryIt: "fn maintenu ou double appui"
            }
        }
    }

    private static let completedKey = "onboardingCompleted"

    var step: Step = .microphone
    var microphoneGranted = false
    var accessibilityGranted = false
    var transcriptionKey = Credentials.get(.transcription) ?? ""
    var anthropicKey = Credentials.get(.anthropic) ?? ""
    var tryText = ""
    /// Message si la touche Globe déclenche aussi une action macOS.
    var globeWarning: String?
    /// Vrai quand l'Accessibilité a été demandée il y a plusieurs secondes sans prendre effet.
    var showAccessibilityRepair = false
    @ObservationIgnored private var accessibilityRequestedAt: Date?
    private static let repairDelay: TimeInterval = 8

    /// Dernière étape validée, pour l'animation de réussite.
    var lastCompleted: Step?

    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored var onFinish: () -> Void = {}

    static var isNeeded: Bool {
        !UserDefaults.standard.bool(forKey: completedKey)
            || !Permissions.isAccessibilityTrusted
            || AVCaptureDevice.authorizationStatus(for: .audio) != .authorized
            || !Credentials.isComplete
    }

    /// Message après un collage : quelle clé a été reconnue, ou pourquoi rien n'a été collé.
    var pasteFeedback: String?

    var transcriptionKeyValid: Bool { APIKeyKind(recognizing: transcriptionKey) == .transcription }
    var anthropicKeyValid: Bool { APIKeyKind(recognizing: anthropicKey) == .anthropic }
    var keysComplete: Bool { transcriptionKeyValid && anthropicKeyValid }

    /// Colle la clé du presse-papiers dans le bon champ, quel que soit l'ordre choisi par l'utilisateur.
    func pasteKeyFromClipboard() {
        let key = NSPasteboard.general.string(forType: .string)?.trimmed ?? ""
        switch APIKeyKind(recognizing: key) {
        case .transcription:
            transcriptionKey = key
            pasteFeedback = "Clé ElevenLabs ajoutée."
        case .anthropic:
            anthropicKey = key
            pasteFeedback = "Clé Anthropic ajoutée."
        case nil:
            pasteFeedback = "Le presse-papiers ne contient pas de clé ElevenLabs (sk_…) ni Anthropic (sk-ant-…)."
        }
    }

    func openCreationPage(for kind: APIKeyKind) {
        let url = switch kind {
        case .transcription: URL(string: "https://elevenlabs.io/app/developers/api-keys")!
        case .anthropic: URL(string: "https://platform.claude.com/settings/keys")!
        }
        NSWorkspace.shared.open(url)
    }

    func isDone(_ step: Step) -> Bool {
        switch step {
        case .microphone: microphoneGranted
        case .accessibility: accessibilityGranted
        case .keys: Credentials.isComplete
        case .tryIt: false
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

    /// Renvoie false si le Trousseau a refusé l'enregistrement (le message est alors affiché).
    @discardableResult
    func saveKeys() -> Bool {
        let saved = Credentials.set(transcriptionKey, for: .transcription)
            && Credentials.set(anthropicKey, for: .anthropic)
        if !saved { pasteFeedback = "Impossible d’enregistrer les clés dans le Trousseau. Réessayez." }
        return saved
    }

    func next() {
        if step == .keys, !saveKeys() { return }
        if let following = Step(rawValue: step.rawValue + 1) {
            step = following
        } else {
            finish()
        }
    }

    func finish() {
        guard saveKeys() else { return }
        UserDefaults.standard.set(true, forKey: Self.completedKey)
        stopPolling()
        onFinish()
    }

    private func refresh() {
        let microphoneWasGranted = microphoneGranted
        let accessibilityWasGranted = accessibilityGranted
        // N'affecter que ce qui change : @Observable notifie même à valeur égale,
        // et l'onboarding entier se redessinait chaque seconde.
        let microphone = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        let accessibility = Permissions.isAccessibilityTrusted
        let globe = Self.globeKeyWarning()
        if microphone != microphoneGranted { microphoneGranted = microphone }
        if accessibility != accessibilityGranted { accessibilityGranted = accessibility }
        if globe != globeWarning { globeWarning = globe }

        let needsRepair = !accessibility
            && (accessibilityRequestedAt.map { Date().timeIntervalSince($0) > Self.repairDelay } ?? false)
        if needsRepair != showAccessibilityRepair { showAccessibilityRepair = needsRepair }

        // Une permission vient d'être accordée sur l'étape affichée : on célèbre puis on avance seul.
        if !microphoneWasGranted, microphoneGranted, step == .microphone { completeAndAdvance(.microphone) }
        if !accessibilityWasGranted, accessibilityGranted, step == .accessibility { completeAndAdvance(.accessibility) }
    }

    private func completeAndAdvance(_ completed: Step) {
        lastCompleted = completed
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(900))
            guard let self, self.step == completed else { return }
            self.next()
        }
    }

    /// Conflits possibles avec les raccourcis de macOS, que Souffle ne peut pas bloquer (il n'intercepte rien) :
    /// - AppleFnUsageType ≠ 0 : un appui sur fn/Globe déclenche aussi une action macOS ;
    /// - Dictée macOS activée : si son raccourci est « appuyer deux fois sur fn », elle démarre avec le mode mains libres.
    private static func globeKeyWarning() -> String? {
        let usage = UserDefaults(suiteName: "com.apple.HIToolbox")?.object(forKey: "AppleFnUsageType") as? Int
        let dictation = UserDefaults(suiteName: "com.apple.assistant.support")?.bool(forKey: "Dictation Enabled") ?? false
        var lines: [String] = []
        if let usage, usage != 0 {
            lines.append("La touche fn/Globe déclenche aussi une action macOS : réglez « Appuyer sur la touche » sur « Ne rien faire » dans Réglages Système › Clavier.")
        }
        if dictation {
            lines.append("Si la Dictée de macOS se lance en même temps que Souffle, changez son raccourci dans Réglages Système › Clavier › Dictée.")
        }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }
}

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
