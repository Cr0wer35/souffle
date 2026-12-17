import AppKit

/// Un seul Souffle à la fois : deux copies ouvertes (l'app installée et celle du DMG) écoutent la même touche et collent
/// chaque dictée deux fois. La seconde montre la première, puis quitte.
@MainActor
enum SingleInstance {
    /// Une mise à jour rouvre Souffle pendant que l'ancien finit d'écrire (3 s au plus, `applicationShouldTerminate`).
    private static let leavingTime: TimeInterval = 5

    /// À appeler avant tout le reste : ni touche, ni micro, ni base ouverts.
    static func quitIfAlreadyOpen() {
        let deadline = Date().addingTimeInterval(leavingTime)
        while let other = other() {
            guard Date() >= deadline else {
                RunLoop.main.run(until: Date().addingTimeInterval(0.1))
                continue
            }
            Log.ui.notice("Another Souffle is open: this one quits")
            if let url = other.bundleURL { show(url) }
            exit(0)
        }
    }

    /// Aucune sans identifiant d'app : le binaire seul des outils de développement.
    private static func other() -> NSRunningApplication? {
        guard let id = Bundle.main.bundleIdentifier else { return nil }
        return NSRunningApplication.runningApplications(withBundleIdentifier: id)
            .first { $0.processIdentifier != getpid() && !$0.isTerminated }
    }

    /// Ouvre la fenêtre du Souffle déjà lancé, comme un clic sur son icône, puis quitte.
    private static func show(_ app: URL) {
        NSWorkspace.shared.openApplication(at: app, configuration: .init()) { _, _ in exit(0) }
        RunLoop.main.run(until: Date().addingTimeInterval(2))
    }
}
