import AppKit
import SwiftUI

/// Dessine une vue comme à l'écran, dans une vraie fenêtre jamais montrée : interrupteurs, champs de saisie et
/// défilements compris, qu'`ImageRenderer` ne sait pas dessiner. En retour, un texte surligné devant une ombre
/// (la carte de la correction en direct) lui échappe : ces vues-là passent par `ImageRenderer`. Outils de rendu seulement.
@MainActor
enum OffscreenWindow {
    static let scale: CGFloat = 2

    /// `size` : la taille de la vue ; nil, celle qu'elle prend pour `width`.
    static func image(of view: some View, size: CGSize? = nil, width: CGFloat? = nil) throws -> NSBitmapImageRep {
        let host = NSHostingController(rootView: view.environment(\.controlActiveState, .key))
        let size = size ?? host.sizeThatFits(in: CGSize(width: width ?? 10_000, height: 20_000))
        let window = ActiveWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.backgroundColor = .clear
        window.isOpaque = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = host.view
        host.view.frame = CGRect(origin: .zero, size: size)
        host.view.layoutSubtreeIfNeeded()
        // SwiftUI pose ses contrôles AppKit au tour de boucle suivant.
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        host.view.layoutSubtreeIfNeeded()
        guard let layer = host.view.layer,
              let context = CGContext(data: nil, width: Int((size.width * scale).rounded()), height: Int((size.height * scale).rounded()),
                                      bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw CocoaError(.fileWriteUnknown) }
        // Dessinée la tête en bas, puis l'image est retournée : Core Graphics ne retourne pas les ombres avec le reste.
        context.scaleBy(x: scale, y: scale)
        layer.render(in: context)
        window.contentView = nil
        guard let image = context.makeImage(), let upright = flipped(image) else { throw CocoaError(.fileWriteUnknown) }
        return NSBitmapImageRep(cgImage: upright)
    }

    private static func flipped(_ image: CGImage) -> CGImage? {
        let (width, height) = (image.width, image.height)
        guard let space = image.colorSpace,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    /// Jamais à l'écran, mais dessinée comme la fenêtre active : sans cela, ses interrupteurs seraient gris.
    private final class ActiveWindow: NSWindow {
        override var isKeyWindow: Bool { true }
        override var isMainWindow: Bool { true }
        override var canBecomeKey: Bool { true }
    }
}
