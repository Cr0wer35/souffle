import AppKit
import AVFoundation
import Observation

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
            case .tryIt: "fn maintenu"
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

    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored var onFinish: () -> Void = {}

    static var isNeeded: Bool {
        !UserDefaults.standard.bool(forKey: completedKey)
            || !Permissions.isAccessibilityTrusted
            || AVCaptureDevice.authorizationStatus(for: .audio) != .authorized
            || !Credentials.isComplete
    }

    var keysComplete: Bool {
        !transcriptionKey.trimmingCharacters(in: .whitespaces).isEmpty
            && !anthropicKey.trimmingCharacters(in: .whitespaces).isEmpty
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

    func saveKeys() {
        Credentials.set(transcriptionKey, for: .transcription)
        Credentials.set(anthropicKey, for: .anthropic)
    }

    func next() {
        if step == .keys { saveKeys() }
        if let following = Step(rawValue: step.rawValue + 1) {
            step = following
        } else {
            finish()
        }
    }

    func finish() {
        saveKeys()
        UserDefaults.standard.set(true, forKey: Self.completedKey)
        stopPolling()
        onFinish()
    }

    private func refresh() {
        microphoneGranted = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        accessibilityGranted = Permissions.isAccessibilityTrusted
        globeWarning = Self.globeKeyWarning()
    }

    /// AppleFnUsageType : 0 = ne rien faire. Toute autre valeur fait aussi réagir macOS à la touche fn/Globe.
    private static func globeKeyWarning() -> String? {
        let usage = UserDefaults(suiteName: "com.apple.HIToolbox")?.object(forKey: "AppleFnUsageType") as? Int
        guard let usage, usage != 0 else { return nil }
        return "La touche fn/Globe déclenche aussi une action macOS. Réglez « Appuyer sur la touche » sur « Ne rien faire » dans Réglages Système › Clavier."
    }
}
