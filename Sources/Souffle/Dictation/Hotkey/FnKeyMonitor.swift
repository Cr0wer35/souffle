import AppKit
import SouffleCore

/// Observe la touche fn sans jamais intercepter le clavier.
///
/// Moniteurs NSEvent passifs (global + local) : macOS leur remet une copie des événements, de façon
/// asynchrone. Un Souffle lent, bloqué ou arrêté ne peut donc pas retarder la frappe dans les autres apps.
/// Pas de CGEventTap actif : c'est ce qui avait figé le clavier. Voir tasks/v1-hardening/plan.md.
@MainActor
final class FnKeyMonitor {
    private static let functionKeyCode: UInt16 = 63
    /// Réglage de secours : `defaults write com.cr0wer35.souffle hotkeyDisabled -bool true`
    private static let disabledKey = "hotkeyDisabled"
    private static let pollInterval: Duration = .milliseconds(50)
    /// Un relâchement de fn n'est « manqué » qu'après ce délai sans événement : avant, il peut simplement
    /// être en attente derrière un thread principal occupé.
    private static let missedReleaseGrace: Double = 0.3

    private let onActions: ([FnStateMachine.Action]) -> Void
    private var machine = FnStateMachine()
    private var monitors: [Any] = []
    private var fnDown = false
    private var watchTask: Task<Void, Never>?
    /// Premier instant où fn a été vu relâché par l'état réel du clavier sans événement reçu.
    private var releaseSeenAt: Double?

    init(onActions: @escaping ([FnStateMachine.Action]) -> Void) {
        self.onActions = onActions
    }

    var isRunning: Bool { !monitors.isEmpty }

    /// Installe les moniteurs. Sans Accessibilité, macOS ne transmet pas les événements clavier : on n'installe rien.
    func start() {
        guard !isRunning else { return }
        guard !UserDefaults.standard.bool(forKey: Self.disabledKey) else {
            Log.hotkey.notice("Hotkey disabled by user default")
            return
        }
        guard AXIsProcessTrusted() else { return }

        let mask: NSEvent.EventTypeMask = [.flagsChanged, .keyDown]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
        }) {
            monitors.append(global)
        }
        // Le moniteur global ne voit pas les événements destinés à Souffle lui-même (onboarding, réglages).
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
            return event
        }) {
            monitors.append(local)
        }
        Log.hotkey.info("Hotkey monitors installed")
    }

    /// Retire les moniteurs ; une dictée en cours est annulée.
    func stop() {
        guard isRunning else { return }
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
        let actions = machine.reset()
        resetTracking()
        emit(actions)
        Log.hotkey.info("Hotkey monitors removed")
    }

    /// La dictée s'est terminée sans passer par fn (durée maximale, échec au démarrage) :
    /// on repart de zéro, sans émettre d'action, pour que le prochain appui démarre normalement.
    func endSession() {
        _ = machine.reset()
        resetTracking()
    }

    // MARK: - Événements

    private func handle(_ event: NSEvent) {
        switch event.type {
        case .flagsChanged where event.keyCode == Self.functionKeyCode:
            setFn(down: event.modifierFlags.contains(.function), at: event.timestamp)
        case .keyDown:
            // Le Cmd+V envoyé par Souffle pour coller n'est pas une frappe de l'utilisateur.
            if event.cgEvent?.getIntegerValueField(.eventSourceUserData) == PasteInserter.syntheticEventMarker { return }
            // fn utilisé comme modificateur (fn+Suppr, fn+flèche) ou frappe juste après un tap.
            emit(machine.otherKeyPressed(at: event.timestamp))
            watchIfNeeded()
        default:
            break
        }
    }

    private func setFn(down: Bool, at time: Double) {
        releaseSeenAt = nil
        guard down != fnDown else { return }
        fnDown = down
        emit(down ? machine.fnDown(at: time) : machine.fnUp(at: time))
        watchIfNeeded()
    }

    /// Tant que fn est tenu ou que la machine attend (maintien à confirmer, second tap), on vérifie toutes les 50 ms :
    /// - l'expiration de la fenêtre du double appui ;
    /// - l'état réel de fn, au cas où un relâchement n'a pas été reçu (saisie sécurisée, app qui capte tout).
    private func watchIfNeeded() {
        watchTask?.cancel()
        guard fnDown || machine.needsTick else { return }
        watchTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.pollInterval)
                guard let self, self.fnDown || self.machine.needsTick else { return }
                // Même horloge que NSEvent.timestamp : secondes depuis le démarrage du Mac.
                let now = ProcessInfo.processInfo.systemUptime
                if self.fnDown, !NSEvent.modifierFlags.contains(.function) {
                    let seenAt = self.releaseSeenAt ?? now
                    self.releaseSeenAt = seenAt
                    if now - seenAt >= Self.missedReleaseGrace {
                        Log.hotkey.notice("fn release not received, recovered from the modifier state")
                        // Daté au moment où le relâchement a été observé, pas à la fin du délai.
                        self.setFn(down: false, at: seenAt)
                        return
                    }
                } else {
                    self.releaseSeenAt = nil
                }
                self.emit(self.machine.tick(at: now))
            }
        }
    }

    private func resetTracking() {
        fnDown = false
        releaseSeenAt = nil
        watchTask?.cancel()
        watchTask = nil
    }

    private func emit(_ actions: [FnStateMachine.Action]) {
        guard !actions.isEmpty else { return }
        onActions(actions)
    }
}
