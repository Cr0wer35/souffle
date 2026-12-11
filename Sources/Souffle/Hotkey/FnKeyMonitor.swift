import AppKit
import SouffleCore

/// Observe la touche fn sans jamais intercepter le clavier.
///
/// Moniteurs NSEvent passifs (global + local) sur `.flagsChanged` : macOS leur remet une copie des
/// événements, de façon asynchrone. Un Souffle lent, bloqué ou arrêté ne peut donc pas retarder la
/// frappe dans les autres apps. Pas de CGEventTap actif : c'est ce qui avait figé le clavier.
/// Voir docs/plans/v1-hardening.md.
@MainActor
final class FnKeyMonitor {
    private static let functionKeyCode: UInt16 = 63
    /// Réglage de secours : `defaults write com.cr0wer35.souffle hotkeyDisabled -bool true`
    private static let disabledKey = "hotkeyDisabled"

    private let onActions: ([FnStateMachine.Action]) -> Void
    private var machine = FnStateMachine()
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var fnDown = false
    private var tickTask: Task<Void, Never>?

    init(onActions: @escaping ([FnStateMachine.Action]) -> Void) {
        self.onActions = onActions
    }

    var isRunning: Bool { globalMonitor != nil }

    /// Installe les moniteurs. Sans Accessibilité, macOS ne transmet pas les événements clavier : on n'installe rien.
    func start() {
        guard !isRunning else { return }
        guard !UserDefaults.standard.bool(forKey: Self.disabledKey) else {
            Log.hotkey.notice("Hotkey disabled by user default")
            return
        }
        guard AXIsProcessTrusted() else { return }

        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
        }
        // Le moniteur global ne voit pas les événements destinés à Souffle lui-même (onboarding, réglages).
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
            return event
        }
        Log.hotkey.info("Hotkey monitors installed")
    }

    /// Retire les moniteurs ; une dictée en cours est annulée.
    func stop() {
        guard isRunning else { return }
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        globalMonitor = nil
        localMonitor = nil
        fnDown = false
        tickTask?.cancel()
        emit(machine.reset())
        Log.hotkey.info("Hotkey monitors removed")
    }

    private func handle(_ event: NSEvent) {
        guard event.keyCode == Self.functionKeyCode else { return }
        let isDown = event.modifierFlags.contains(.function)
        guard isDown != fnDown else { return }
        fnDown = isDown
        emit(isDown ? machine.fnDown(at: event.timestamp) : machine.fnUp(at: event.timestamp))
        scheduleTickIfNeeded()
    }

    /// Tant qu'un second tap est attendu, on vérifie l'expiration de la fenêtre.
    private func scheduleTickIfNeeded() {
        tickTask?.cancel()
        guard machine.isAwaitingSecondTap else { return }
        tickTask = Task { @MainActor [weak self] in
            while let self, self.machine.isAwaitingSecondTap, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(50))
                // Même horloge que NSEvent.timestamp : secondes depuis le démarrage du Mac.
                self.emit(self.machine.tick(at: ProcessInfo.processInfo.systemUptime))
            }
        }
    }

    private func emit(_ actions: [FnStateMachine.Action]) {
        guard !actions.isEmpty else { return }
        onActions(actions)
    }
}
