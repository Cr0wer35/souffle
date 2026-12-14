import AppKit
import Observation
import SouffleCore

/// La saisie d'une combinaison de touches : pendant qu'elle attend, la prochaine touche tapée dans Souffle est lue, et
/// elle seule. Rien n'est écouté en dehors de la fenêtre.
@MainActor
@Observable
final class CorrectionKeyForm {
    private(set) var isRecording = false
    /// Pourquoi la dernière combinaison tapée ne convient pas.
    private(set) var refusal: KeyCombination.Refusal?
    @ObservationIgnored private var monitor: Any?
    @ObservationIgnored private var onChosen: (KeyCombination) -> Void = { _ in }

    /// `taken` : les raccourcis déjà pris par Souffle et par macOS.
    func record(taken: [KeyCombination], onChosen: @escaping (KeyCombination) -> Void) {
        stop()
        self.onChosen = onChosen
        isRecording = true
        refusal = nil
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown]) { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event, taken: taken) ?? false } ? nil : event
        }
    }

    func stop() {
        monitor.map(NSEvent.removeMonitor)
        monitor = nil
        isRecording = false
    }

    /// Vrai si l'événement est pour la saisie : Échap la quitte, un clic aussi, sans être pris.
    private func handle(_ event: NSEvent, taken: [KeyCombination]) -> Bool {
        guard event.type == .keyDown else {
            stop()
            return false
        }
        let flags = event.modifierFlags.rawValue
        if event.keyCode == 0x35 { // kVK_Escape
            stop()
            return true
        }
        switch KeyCombination.typed(keyCode: event.keyCode, character: event.characters(byApplyingModifiers: []), flags: flags,
                                    taken: taken) {
        case .success(let keys):
            refusal = nil
            stop()
            onChosen(keys)
        case .failure(let refusal):
            self.refusal = refusal
        }
        return true
    }
}
