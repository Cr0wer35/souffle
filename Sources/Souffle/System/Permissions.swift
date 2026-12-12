import AppKit
import ApplicationServices

/// Seules permissions demandées : Micro et Accessibilité.
@MainActor
enum Permissions {
    static var isAccessibilityTrusted: Bool {
        AXIsProcessTrusted()
    }

    /// Demande système : inscrit Souffle dans la liste Accessibilité et propose d'ouvrir Réglages Système.
    /// Si l'app y est déjà (refusée), on ouvre directement le bon panneau.
    static func requestAccessibility() {
        guard !AXIsProcessTrusted() else { return }
        // Valeur de kAXTrustedCheckOptionPrompt, écrite en dur : la constante C n'est pas concurrency-safe en Swift 6.
        if !AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) {
            let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
            NSWorkspace.shared.open(url)
        }
    }

    /// Efface l'entrée Accessibilité de Souffle puis la redemande. Sert quand l'interrupteur est activé
    /// dans Réglages mais ne s'applique pas : l'entrée a été créée pour une version signée autrement.
    /// Sans risque : Souffle n'intercepte pas le clavier, il ne fait qu'écouter fn.
    static func repairAccessibility() {
        let reset = Process()
        reset.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        reset.arguments = ["reset", "Accessibility", Bundle.main.bundleIdentifier ?? "com.cr0wer35.souffle"]
        do {
            try reset.run()
            reset.waitUntilExit()
            Log.permissions.notice("Accessibility entry reset (status \(reset.terminationStatus, privacy: .public))")
        } catch {
            Log.permissions.error("tccutil failed: \(error.localizedDescription, privacy: .public)")
        }
        requestAccessibility()
    }
}
