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
}
