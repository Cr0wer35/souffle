import AppKit
import SwiftUI

/// Fenêtre de Souffle (onboarding, réglages).
/// Souffle vit dans la barre des menus ; tant qu'une de ses fenêtres est ouverte, il apparaît
/// aussi dans le Dock et dans ⌘Tab, puis y disparaît à la fermeture.
@MainActor
final class AppWindow: NSObject, NSWindowDelegate {
    /// Fenêtre que l'utilisateur agrandit : taille d'ouverture (aussi la taille minimale) et nom sous lequel macOS
    /// retient sa taille et sa place d'un lancement à l'autre.
    struct Resizing {
        let size: CGSize
        let autosaveName: String
    }

    private let window: NSWindow
    private var hasBeenPositioned = false
    /// Taille minimale du contenu, tenue par `windowWillResize` : `contentMinSize` seul ne suffisait pas.
    private var minimumContentSize: CGSize?

    init<Content: View>(title: String, transparentTitlebar: Bool = false, resizing: Resizing? = nil, rootView: Content) {
        let hosting = NSHostingController(rootView: rootView)
        // Taille fixe, calculée une fois : suivre la taille préférée du contenu relançait une mise en page
        // de toute la fenêtre à chaque image d'animation (jusqu'à 120 par seconde).
        hosting.sizingOptions = []
        window = NSWindow(contentViewController: hosting)
        super.init()

        window.title = title
        // Les écrans sont dessinés pour le thème clair : en mode sombre, les textes sans couleur
        // explicite passaient en blanc sur fond blanc.
        window.appearance = NSAppearance(named: .aqua)
        window.styleMask = [.titled, .closable]
        if transparentTitlebar {
            window.styleMask.insert(.fullSizeContentView)
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
        }
        window.isReleasedWhenClosed = false
        window.delegate = self
        // La taille vient du contenu SwiftUI : on l'applique avant de centrer, sinon la fenêtre
        // est centrée à sa taille initiale puis s'agrandit vers la droite et le bas.
        // Sans sizingOptions, `view.fittingSize` vaut zéro : on demande la taille à SwiftUI.
        guard let resizing else {
            window.setContentSize(hosting.sizeThatFits(in: CGSize(width: 10_000, height: 10_000)))
            return
        }
        window.styleMask.insert([.resizable, .miniaturizable])
        window.contentMinSize = resizing.size
        minimumContentSize = resizing.size
        window.setContentSize(resizing.size)
        // Taille et place du dernier lancement, si macOS les a retenues : la fenêtre n'est alors pas recentrée.
        hasBeenPositioned = window.setFrameUsingName(resizing.autosaveName)
        window.setFrameAutosaveName(resizing.autosaveName)
        // Une taille retenue plus petite que le minimum (d'une version précédente) est agrandie.
        if window.contentLayoutRect.width < resizing.size.width || window.contentLayoutRect.height < resizing.size.height {
            window.setContentSize(CGSize(width: max(window.contentLayoutRect.width, resizing.size.width),
                                         height: max(window.contentLayoutRect.height, resizing.size.height)))
        }
    }

    func show() {
        NSApp.setActivationPolicy(.regular)
        if !hasBeenPositioned {
            window.center()
            hasBeenPositioned = true
        }
        // Depuis macOS 14, une app lancée sans clic de l'utilisateur ne passe pas au premier plan
        // avec activate() seul : orderFrontRegardless() place quand même la fenêtre devant.
        window.orderFrontRegardless()
        window.makeKey()
        NSApp.activate()
    }

    var isVisible: Bool { window.isVisible }

    func close() {
        window.close()
    }

    /// Jamais plus petite que le minimum : les écrans sont dessinés pour lui.
    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        guard let minimum = minimumContentSize else { return frameSize }
        let minimumFrame = sender.frameRect(forContentRect: NSRect(origin: .zero, size: minimum)).size
        return NSSize(width: max(frameSize.width, minimumFrame.width), height: max(frameSize.height, minimumFrame.height))
    }

    func windowWillClose(_ notification: Notification) {
        let othersVisible = NSApp.windows.contains { $0 !== window && $0.isVisible && $0.canBecomeMain }
        if !othersVisible {
            NSApp.setActivationPolicy(.accessory)
        }
    }
}
