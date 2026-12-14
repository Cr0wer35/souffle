import AppKit
import ApplicationServices

/// Slack, Notion et les autres apps Electron ne montrent leurs champs à l'accessibilité que si on le leur demande. Demandé
/// une fois par lancement de l'app, seulement là où la correction en direct est allumée, et repris dès qu'elle ne l'est plus.
@MainActor
final class ElectronAccessibility {
    private var asked: Set<pid_t> = []

    func ask(_ app: NSRunningApplication) {
        let pid = app.processIdentifier
        guard AXIsProcessTrusted(), let bundle = app.bundleURL, asked.insert(pid).inserted else { return }
        let framework = bundle.appending(path: "Contents/Frameworks/Electron Framework.framework")
        guard FileManager.default.fileExists(atPath: framework.path) else { return }
        Task {
            let isDone = await Self.show(true, in: pid)
            Log.liveCorrection.info("electron fields asked done=\(isDone, privacy: .public)")
            // Occupée (elle se lance) : redemandé à son prochain passage au premier plan.
            if !isDone { forget(pid) }
        }
    }

    /// « Jamais » dans cette app : elle cesse de tenir ses champs lisibles. VoiceOver, lui, en a besoin.
    func release(_ pid: pid_t) {
        guard asked.remove(pid) != nil, !NSWorkspace.shared.isVoiceOverEnabled else { return }
        Task { await Self.show(false, in: pid) }
    }

    func releaseAll() {
        asked.forEach(release)
    }

    /// Une app qui ne répond pas fait attendre : jamais sur le thread principal.
    @discardableResult
    private static func show(_ shown: Bool, in pid: pid_t) async -> Bool {
        await Task.detached(priority: .utility) {
            AXNode.application(pid).set("AXManualAccessibility", shown ? kCFBooleanTrue : kCFBooleanFalse)
        }.value
    }

    /// Un numéro de processus peut resservir.
    func forget(_ pid: pid_t) {
        asked.remove(pid)
    }
}
