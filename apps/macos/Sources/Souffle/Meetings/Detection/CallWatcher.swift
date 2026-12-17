import ApplicationServices
import Foundation
import SouffleCore

/// Regarde toutes les 2 s si un appel a commencé ou s'est fini, et dit quoi faire (`CallOfferPolicy`). Ne tourne que
/// Notetaker allumé.
///
/// Sans enregistrement : micro (serveur audio) et titres des fenêtres des apps qui l'utilisent (accessibilité), puis
/// `CallDetector`. Pendant un enregistrement : le micro seul, jamais l'accessibilité, pour qu'un onglet changé ne
/// finisse jamais une réunion. Sans accessibilité, rien n'est lu et tout est oublié. Les journaux ne disent que le
/// service proposé.
@MainActor
final class CallWatcher {
    private static let interval: Duration = .seconds(2)

    private let isRecording: () -> Bool
    private var policy = CallOfferPolicy()
    private var loop: Task<Void, Never>?
    private var onAction: (CallOfferAction) -> Void = { _ in }

    /// L'appel suivi en ce moment, proposé ou non.
    var call: CallDetection? { policy.call }

    init(isRecording: @escaping () -> Bool) {
        self.isRecording = isRecording
    }

    func start(onAction: @escaping (CallOfferAction) -> Void) {
        guard loop == nil else { return }
        self.onAction = onAction
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.tick()
                try? await Task.sleep(for: Self.interval)
            }
        }
    }

    func stop() {
        loop?.cancel()
        loop = nil
        withdrawIfOffered()
        policy.reset()
    }

    /// « Pas cette fois ».
    func decline() {
        policy.decline()
    }

    private func tick() async {
        let recording = isRecording()
        if recording, !policy.isRecording { policy.recordingStarted() }
        if !recording, policy.isRecording { policy.recordingStopped() }
        let now = ProcessInfo.processInfo.systemUptime

        if recording {
            // Sans appel reconnu, sa fin se devine au silence (`MeetingSilence`).
            guard let call = policy.call, let microphone = await CallSignalReader.microphoneUse() else { return }
            act(policy.update(detection: nil, detectedAppUsesMicrophone: microphone[call.appBundleID] ?? false, at: now))
            return
        }
        guard AXIsProcessTrusted() else {
            withdrawIfOffered()
            policy.reset()
            return
        }
        let signals = await CallSignalReader.signals()
        // L'enregistrement a pu commencer pendant la lecture : le tour suivant le verra.
        guard !isRecording() else { return }
        let usesMicrophone = policy.call.map { call in
            signals.contains { $0.bundleID == call.appBundleID && $0.usesMicrophone }
        } ?? false
        act(policy.update(detection: CallDetector.detect(signals), detectedAppUsesMicrophone: usesMicrophone, at: now))
    }

    private func act(_ action: CallOfferAction?) {
        guard let action else { return }
        if case .offer(let call) = action {
            Log.meetings.notice("offer platform=\(call.platform.rawValue, privacy: .public)")
        }
        onAction(action)
    }

    /// Une carte montrée ne doit pas rester quand plus rien n'est suivi.
    private func withdrawIfOffered() {
        guard policy.call != nil, !policy.isRecording else { return }
        onAction(.withdraw)
    }
}
