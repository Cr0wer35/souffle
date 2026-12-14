import AppKit
import ApplicationServices

/// Slack, Notion et les autres apps Electron ne montrent leurs champs à l'accessibilité que si on le leur demande. Demandé
/// une fois par lancement de l'app, seulement là où la correction en direct est allumée ; oublié quand l'app se ferme.
@MainActor
final class ElectronAccessibility {
    private var asked: Set<pid_t> = []

    func ask(_ app: NSRunningApplication) {
        let pid = app.processIdentifier
        guard AXIsProcessTrusted(), let bundle = app.bundleURL, asked.insert(pid).inserted else { return }
        // Une app qui ne répond pas fait attendre : jamais sur le thread principal.
        Task.detached(priority: .utility) {
            let framework = bundle.appending(path: "Contents/Frameworks/Electron Framework.framework")
            guard FileManager.default.fileExists(atPath: framework.path) else { return }
            let isDone = AXNode.application(pid).set("AXManualAccessibility", kCFBooleanTrue)
            Log.liveCorrection.info("electron fields asked done=\(isDone, privacy: .public)")
        }
    }

    /// Un numéro de processus peut resservir.
    func forget(_ pid: pid_t) {
        asked.remove(pid)
    }
}
