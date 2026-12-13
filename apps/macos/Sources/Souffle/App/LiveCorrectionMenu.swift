import AppKit
import SouffleCore

/// La ligne de la correction en direct dans le menu de la barre, et son sous-menu : pause, « Jamais dans <app> », touche
/// Tab, réglages. Relue à chaque ouverture du menu ; cachée quand la correction en direct est coupée.
@MainActor
final class LiveCorrectionMenu: NSObject {
    private static let pauseDuration: TimeInterval = 3600

    /// La correction en direct, si elle existe.
    var controller: () -> LiveCorrectionController? = { nil }
    /// Un choix vient d'être fait depuis le menu : la page Réglages le relit.
    var onChange: () -> Void = {}
    var onOpenSettings: () -> Void = {}
    /// L'interrupteur de la touche Tab, toujours à portée du menu : si le clavier se comportait mal, il la rend.
    var isTabOn: () -> Bool = { false }
    var onToggleTab: () -> Void = {}
    /// Clé refusée, réseau absent… : prend la place du titre au lieu d'ajouter une ligne.
    var status: LiveCorrectionController.Status?

    let item = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let submenu = NSMenu()
    private let pauseItem = NSMenuItem(title: "", action: #selector(togglePause), keyEquivalent: "")
    private let neverItem = NSMenuItem(title: "", action: #selector(toggleNever), keyEquivalent: "")
    private let tabItem = NSMenuItem(title: "", action: #selector(toggleTab), keyEquivalent: "")
    private let settingsItem = NSMenuItem(title: "Régler la correction…", action: #selector(openSettings), keyEquivalent: "")

    override init() {
        super.init()
        for line in [pauseItem, neverItem, .separator(), tabItem, settingsItem] {
            if !line.isSeparatorItem { line.target = self }
            submenu.addItem(line)
        }
        item.submenu = submenu
    }

    /// Ligne d'essai, dans les versions de mesure seulement.
    func append(_ line: NSMenuItem) {
        submenu.addItem(line)
    }

    func update() {
        guard let controller = controller() else {
            item.isHidden = true
            return
        }
        item.isHidden = false
        let app = controller.currentApp
        item.title = status?.menuTitle ?? Self.title(mode: controller.currentMode, app: app?.name,
                                                     pausedUntil: controller.isPaused ? Preferences.liveCorrectionPausedUntil : nil)
        pauseItem.title = controller.isPaused ? "Reprendre la correction" : "Pause pendant 1 heure"
        if let app, Preferences.liveCorrectionRules.canChoose(for: app.bundleID) {
            neverItem.isHidden = false
            neverItem.title = controller.currentMode == nil ? "Corriger dans \(app.name)" : "Jamais dans \(app.name)"
        } else {
            neverItem.isHidden = true
        }
        // Tab coupée, la touche de correction (jamais celle de la dictée) est le seul geste : la ligne la nomme.
        let gesture = CorrectionGesture.for(dictationKey: Preferences.dictationKey)
        tabItem.title = isTabOn() ? "Ne plus corriger avec Tab" : "Corriger aussi avec Tab (\(gesture.label) seule pour l’instant)"
    }

    static func title(mode: CorrectionMode?, app: String?, pausedUntil: Date?) -> String {
        if let pausedUntil {
            let parts = Calendar.current.dateComponents([.hour, .minute], from: pausedUntil)
            let time = "\(parts.hour ?? 0)\u{00A0}h\u{00A0}\(String(format: "%02d", parts.minute ?? 0))"
            return "Correction en direct\u{00A0}: en pause jusqu’à \(time)"
        }
        guard let mode else { return "Correction en direct\u{00A0}: jamais" + (app.map { " dans \($0)" } ?? "") }
        return "Correction en direct\u{00A0}: \(mode.title.prefix(1).lowercased() + mode.title.dropFirst())"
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

    @objc private func toggleTab() { onToggleTab() }

    @objc private func openSettings() { onOpenSettings() }
}
