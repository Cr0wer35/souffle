import AppKit

/// Le logo : la mascotte, un curseur de texte debout (capsule citron) avec deux yeux, sur une grille 40 × 88.
enum LogoImage {
    /// Icône monochrome de la barre des menus (macOS la teinte selon le thème) : la capsule, yeux évidés.
    static func menuBarTemplate() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { rect in
            let scale = rect.height / grid.height
            let origin = CGPoint(x: (rect.width - grid.width * scale) / 2, y: 0)
            drawMark(origin: origin, scale: scale, body: .black, eyes: .clear, eyeScale: 1.35)
            return true
        }
        image.isTemplate = true
        return image
    }

    /// Icône d'app : fond vert profond, curseur citron aux yeux sombres.
    static func appIcon(size: CGFloat = 512) -> NSImage {
        NSImage(size: NSSize(width: size, height: size), flipped: true) { rect in
            let corner = rect.width * 0.225
            deepGreen.setFill()
            NSBezierPath(roundedRect: rect, xRadius: corner, yRadius: corner).fill()

            // La capsule occupe les deux tiers de la hauteur, centrée.
            let scale = rect.height * 0.66 / grid.height
            let origin = CGPoint(x: (rect.width - grid.width * scale) / 2, y: (rect.height - grid.height * scale) / 2)
            drawMark(origin: origin, scale: scale, body: lime, eyes: deepGreen, eyeScale: 1)
            return true
        }
    }

    private static let grid = CGSize(width: 40, height: 88)
    private static let deepGreen = NSColor(srgbRed: 0.098, green: 0.180, blue: 0.020, alpha: 1)
    private static let lime = NSColor(srgbRed: 0.616, green: 0.910, blue: 0.200, alpha: 1)

    /// Capsule de 36 × 84 (rayon 18) dans la grille 40 × 88 ; yeux à 26 du haut, écartés de 14.
    private static func drawMark(origin: CGPoint, scale: CGFloat, body: NSColor, eyes: NSColor, eyeScale: CGFloat) {
        func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> NSRect {
            NSRect(x: origin.x + x * scale, y: origin.y + y * scale, width: w * scale, height: h * scale)
        }
        body.setFill()
        NSBezierPath(roundedRect: r(2, 2, 36, 84), xRadius: 18 * scale, yRadius: 18 * scale).fill()

        let eyeWidth = 7.2 * eyeScale
        let eyeHeight = 10 * eyeScale
        let context = NSGraphicsContext.current
        // Yeux évidés pour le gabarit monochrome : on efface la capsule au lieu de peindre.
        if eyes == .clear { context?.compositingOperation = .clear }
        eyes.setFill()
        for centerX in [13.0, 27.0] {
            NSBezierPath(ovalIn: r(centerX - eyeWidth / 2, 26 - eyeHeight / 2, eyeWidth, eyeHeight)).fill()
        }
        context?.compositingOperation = .sourceOver
    }
}
