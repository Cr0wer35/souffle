import AppKit
import SouffleCore

/// Observe la touche de dictée choisie (fn, ⌥ droite ou ⌘ droite) sans jamais intercepter le clavier.
///
/// Moniteurs NSEvent passifs (global + local) : macOS leur remet une copie des événements, de façon
/// asynchrone. Un Souffle lent, bloqué ou arrêté ne peut donc pas retarder la frappe dans les autres apps.
/// Pas de CGEventTap actif : c'est ce qui avait figé le clavier. Voir tasks/v1-hardening/plan.md.
@MainActor
final class DictationKeyMonitor {
    /// Réglage de secours : `defaults write com.cr0wer35.souffle hotkeyDisabled -bool true`
    private static let disabledKey = "hotkeyDisabled"
    private static let pollInterval: Duration = .milliseconds(50)
    /// Un relâchement de la touche n'est « manqué » qu'après ce délai sans événement : avant, il peut
    /// simplement être en attente derrière un thread principal occupé.
    private static let missedReleaseGrace: Double = 0.3

    private let onActions: ([FnStateMachine.Action]) -> Void
    private var machine = FnStateMachine()
    private var monitors: [Any] = []
    /// Touche suivie ; relue dans les préférences à chaque événement de modificateur.
    private var key = Preferences.dictationKey
    private var isHeld = false
    private var watchTask: Task<Void, Never>?
    /// Premier instant où la touche a été vue relâchée par l'état réel du clavier sans événement reçu.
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

    /// La dictée s'est terminée sans passer par la touche (durée maximale, échec au démarrage) :
    /// on repart de zéro, sans émettre d'action, pour que le prochain appui démarre normalement.
    func endSession() {
        _ = machine.reset()
        resetTracking()
    }

    // MARK: - Événements

    private func handle(_ event: NSEvent) {
        switch event.type {
        case .flagsChanged:
            followChosenKey()
            // Seule la touche choisie compte : sa jumelle de gauche a un autre code.
            guard event.keyCode == key.keyCode else { return }
            setHeld(key.isDown(modifierRawValue: event.modifierFlags.rawValue), at: event.timestamp)
        case .keyDown:
            // Le Cmd+V envoyé par Souffle pour coller n'est pas une frappe de l'utilisateur.
            if event.cgEvent?.getIntegerValueField(.eventSourceUserData) == SyntheticEvent.marker { return }
            // Touche utilisée comme modificateur (fn+Suppr, ⌘ droite+Tab), touche effleurée, ou frappe après un tap.
            emit(machine.otherKeyPressed(at: event.timestamp))
            watchIfNeeded()
        default:
            break
        }
    }

    /// Le réglage a changé : la nouvelle touche est suivie tout de suite, sans relance.
    /// Une dictée commencée avec l'ancienne est annulée : sa fin ne viendrait jamais.
    private func followChosenKey() {
        let chosen = Preferences.dictationKey
        guard chosen != key else { return }
        key = chosen
        let actions = machine.reset()
        resetTracking()
        emit(actions)
        Log.hotkey.info("Dictation key set to \(chosen.rawValue, privacy: .public)")
    }

    private func setHeld(_ down: Bool, at time: Double) {
        releaseSeenAt = nil
        guard down != isHeld else { return }
        isHeld = down
        emit(down ? machine.fnDown(at: time) : machine.fnUp(at: time))
        watchIfNeeded()
    }

    /// Tant que la touche est tenue ou que la machine attend (maintien à confirmer, second tap), on vérifie
    /// toutes les 50 ms :
    /// - l'expiration de la fenêtre du double appui ;
    /// - l'état réel de la touche, au cas où un relâchement n'a pas été reçu (saisie sécurisée, app qui capte tout).
    private func watchIfNeeded() {
        watchTask?.cancel()
        guard isHeld || machine.needsTick else { return }
        watchTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.pollInterval)
                guard let self, self.isHeld || self.machine.needsTick else { return }
                // Même horloge que NSEvent.timestamp : secondes depuis le démarrage du Mac.
                let now = ProcessInfo.processInfo.systemUptime
                if self.isHeld, !self.key.mayBeDown(modifierRawValue: NSEvent.modifierFlags.rawValue) {
                    let seenAt = self.releaseSeenAt ?? now
                    self.releaseSeenAt = seenAt
                    if now - seenAt >= Self.missedReleaseGrace {
                        Log.hotkey.notice("Dictation key release not received, recovered from the modifier state")
                        // Daté au moment où le relâchement a été observé, pas à la fin du délai.
                        self.setHeld(false, at: seenAt)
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
        isHeld = false
        releaseSeenAt = nil
        watchTask?.cancel()
        watchTask = nil
    }

    private func emit(_ actions: [FnStateMachine.Action]) {
        guard !actions.isEmpty else { return }
        onActions(actions)
    }
}
