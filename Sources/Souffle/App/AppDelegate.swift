import AppKit
import AVFoundation

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private var controller: DictationController?
    private let settingsWindow = SettingsWindowController()

    func applicationDidFinishLaunching(_ notification: Notification) {
        setUpStatusItem()
        Permissions.requestMicrophone()
        Permissions.promptAccessibilityIfNeeded()

        let controller = DictationController(openSettings: { [weak self] in self?.openSettings() })
        controller.start()
        self.controller = controller

        if !Credentials.isComplete {
            openSettings()
        }
    }

    private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = LogoImage.menuBarTemplate()
        item.button?.setAccessibilityLabel("Souffle")

        let menu = NSMenu()
        menu.addItem(withTitle: "Maintenez fn pour dicter", action: nil, keyEquivalent: "").isEnabled = false
        menu.addItem(.separator())
        menu.addItem(withTitle: "Réglages…", action: #selector(openSettingsFromMenu), keyEquivalent: ",").target = self
        menu.addItem(withTitle: "Quitter Souffle", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        statusItem = item
    }

    @objc private func openSettingsFromMenu() {
        openSettings()
    }

    private func openSettings() {
        settingsWindow.show()
    }
}
