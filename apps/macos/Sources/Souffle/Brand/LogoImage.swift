import AppKit

/// Le logo : la mascotte, un curseur de texte debout (capsule citron) avec deux yeux, sur une grille 40 × 88.
enum LogoImage {
    /// Icône monochrome de la barre des menus (macOS la teinte selon le thème) : la capsule, yeux évidés.
    static func menuBarTemplate(size: CGFloat = 18) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: true) { rect in
            let scale = rect.height / grid.height
            let origin = CGPoint(x: (rect.width - grid.width * scale) / 2, y: 0)
            drawMark(origin: origin, scale: scale, body: .black, eyes: .clear, eyeScale: 1.35)
            return true
        }
        image.isTemplate = true
        return image
    }

    /// Pendant l'enregistrement d'une réunion : la même icône, avec un point rouge. Pas un modèle (le rouge doit
    /// rester rouge) : la capsule prend la couleur du texte du thème au moment du dessin.
    static func menuBarRecording(size: CGFloat = 18) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: true) { rect in
            let scale = rect.height / grid.height
            let origin = CGPoint(x: (rect.width - grid.width * scale) / 2, y: 0)
            drawMark(origin: origin, scale: scale, body: .labelColor, eyes: .clear, eyeScale: 1.35)
            NSColor.systemRed.setFill()
            let dot = rect.height * 7 / 18
            NSBezierPath(ovalIn: NSRect(x: rect.maxX - dot, y: rect.maxY - dot, width: dot, height: dot)).fill()
            return true
        }
        image.isTemplate = false
        return image
    }

    /// Icône d'app : fond clair (blanc vers citron très pâle), le curseur citron debout, son ombre au sol.
    static func appIcon(size: CGFloat = 512) -> NSImage {
        NSImage(size: NSSize(width: size, height: size), flipped: true) { rect in
            let corner = rect.width * 0.225
            let tile = NSBezierPath(roundedRect: rect, xRadius: corner, yRadius: corner)
            NSGradient(starting: .white, ending: lime50)?.draw(in: tile, angle: 90)
            lime200.setStroke()
            tile.lineWidth = max(1, rect.width / 256)
            tile.stroke()

            // La capsule occupe 62 % de la hauteur, un peu au-dessus du centre pour laisser place à l'ombre.
            let scale = rect.height * 0.62 / grid.height
            let markHeight = grid.height * scale
            let origin = CGPoint(x: (rect.width - grid.width * scale) / 2, y: (rect.height - markHeight) / 2 - rect.height * 0.03)
            let shadowWidth = grid.width * scale * 1.1
            deepGreen.withAlphaComponent(0.12).setFill()
            NSBezierPath(ovalIn: NSRect(x: (rect.width - shadowWidth) / 2, y: origin.y + markHeight - rect.height * 0.015,
                                        width: shadowWidth, height: rect.height * 0.05)).fill()
            drawMark(origin: origin, scale: scale, body: lime, eyes: deepGreen, eyeScale: 1)
            return true
        }
    }

    private static let grid = CGSize(width: 40, height: 88)
    private static let deepGreen = NSColor(srgbRed: 0.098, green: 0.180, blue: 0.020, alpha: 1)
    private static let lime = NSColor(srgbRed: 0.616, green: 0.910, blue: 0.200, alpha: 1)
    private static let lime50 = NSColor(srgbRed: 0.965, green: 0.996, blue: 0.906, alpha: 1)
    private static let lime200 = NSColor(srgbRed: 0.839, green: 0.980, blue: 0.612, alpha: 1)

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
