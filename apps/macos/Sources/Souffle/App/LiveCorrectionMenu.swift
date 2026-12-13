import AppKit
import SouffleCore

/// Les lignes de la correction en direct dans le menu de la barre : le mode de l'app courante, la pause d'une heure,
/// « Jamais dans <app> ». Relues à chaque ouverture du menu ; cachées quand la correction en direct est coupée.
@MainActor
final class LiveCorrectionMenu: NSObject {
    private static let pauseDuration: TimeInterval = 3600

    /// La correction en direct, si elle existe.
    var controller: () -> LiveCorrectionController? = { nil }
    /// Un choix vient d'être fait depuis le menu : la page Réglages le relit.
    var onChange: () -> Void = {}

    private let modeItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let pauseItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let neverItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")

    override init() {
        super.init()
        modeItem.isEnabled = false
        pauseItem.target = self
        pauseItem.action = #selector(togglePause)
        neverItem.target = self
        neverItem.action = #selector(toggleNever)
    }

    var items: [NSMenuItem] { [modeItem, pauseItem, neverItem] }

    func update() {
        guard let controller = controller() else {
            items.forEach { $0.isHidden = true }
            return
        }
        items.forEach { $0.isHidden = false }
        let app = controller.currentApp
        modeItem.title = Self.modeTitle(mode: controller.currentMode, app: app?.name,
                                        pausedUntil: controller.isPaused ? Preferences.liveCorrectionPausedUntil : nil)
        pauseItem.title = controller.isPaused ? "Reprendre la correction" : "Pause pendant 1 heure"
        let rules = Preferences.liveCorrectionRules
        if let app, rules.canChoose(for: app.bundleID) {
            neverItem.title = controller.currentMode == nil ? "Corriger dans \(app.name)" : "Jamais dans \(app.name)"
        } else {
            neverItem.isHidden = true
        }
    }

    static func modeTitle(mode: CorrectionMode?, app: String?, pausedUntil: Date?) -> String {
        if let pausedUntil {
            let parts = Calendar.current.dateComponents([.hour, .minute], from: pausedUntil)
            let time = "\(parts.hour ?? 0)\u{00A0}h\u{00A0}\(String(format: "%02d", parts.minute ?? 0))"
            return "Correction en direct\u{00A0}: en pause jusqu’à \(time)"
        }
        let place = app.map { " dans \($0)" } ?? ""
        return "Correction en direct\(place)\u{00A0}: \(mode?.title ?? "jamais")"
    }

    @objc private func togglePause() {
        guard let controller = controller() else { return }
        if controller.isPaused {
            controller.resumeFromPause()
        } else {
            controller.pause(until: Date().addingTimeInterval(Self.pauseDuration))
        }
    }

    /// « Jamais dans <app> », ou l'inverse : l'app reprend le mode par défaut.
    @objc private func toggleNever() {
        guard let controller = controller(), let app = controller.currentApp else { return }
        var choices = Preferences.liveCorrectionAppChoices
        choices[app.bundleID.lowercased()] = controller.currentMode == nil ? .mode(Preferences.liveCorrectionMode) : .never
        Preferences.liveCorrectionAppChoices = choices
        controller.reloadRules()
        onChange()
    }
}
