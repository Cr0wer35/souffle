#if LIVE_CORRECTION_PROBE
import AppKit
import os
import SouffleCore

/// « Mesurer ce champ » (tasks/web-fields/plan.md, phase 1) : ce qu'une app laisse lire, placer et sélectionner dans le
/// champ où l'on écrit. Journalise des rôles, des nombres, des longueurs et des temps, jamais un mot.
/// Compilée seulement avec `-D LIVE_CORRECTION_PROBE`, comme `LiveCorrectionProbe`.
@MainActor
final class WebFieldProbe: NSObject {
    /// Le temps que le menu se ferme et que l'app reprenne le focus.
    private static let delay: Duration = .seconds(1)
    private static let underlineDuration: Duration = .seconds(6)

    private let overlay = UnderlineOverlay()
    private let item = NSMenuItem(title: "Mesurer ce champ", action: #selector(measure), keyEquivalent: "")
    private var isMeasuring = false

    func makeMenuItem() -> NSMenuItem {
        item.target = self
        return item
    }

    /// Sans le reste de l'app, à côté de celle qui tourne : mesure le champ actif dans `seconds` secondes, puis quitte.
    ///   open -n dist/mesure/Souffle.app --args --measure-field 5
    static func measureAlone(after seconds: Int) {
        let probe = WebFieldProbe()
        Task {
            try? await Task.sleep(for: .seconds(seconds))
            await probe.run()
            exit(0)
        }
    }

    @objc private func measure() {
        guard !isMeasuring else { return }
        isMeasuring = true
        item.title = "Mesure en cours…"
        Task {
            try? await Task.sleep(for: Self.delay)
            await run()
            item.title = "Mesurer ce champ"
            isMeasuring = false
        }
    }

    private func run() async {
        guard let app = NSWorkspace.shared.frontmostApplication else { return }
        let target = WebFieldMeasure.Target(pid: app.processIdentifier, name: app.bundleIdentifier ?? "?", bundlePath: app.bundleURL?.path)
        let words = await Task.detached(priority: .userInitiated) { WebFieldMeasure.run(target) }.value
        // Les pointillés se jugent à l'œil : ils doivent être sous le dernier mot de chaque ligne.
        overlay.show(words.map(Self.onScreen))
        NSSound(named: words.isEmpty ? "Basso" : "Glass")?.play()
        try? await Task.sleep(for: Self.underlineDuration)
        overlay.hide()
    }

    /// Des coordonnées d'accessibilité (origine en haut de l'écran principal) à celles d'AppKit.
    private static func onScreen(_ rect: CGRect) -> CGRect {
        AccessibilityGeometry.appKitRect(rect, primaryHeight: NSScreen.screens.first?.frame.maxY ?? 0)
    }
}
#endif
