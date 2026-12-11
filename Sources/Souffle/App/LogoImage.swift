import AppKit

/// Le logo : un « s » d'un seul trait suivi d'un curseur, sur une grille 64 × 64.
enum LogoImage {
    /// Icône monochrome de la barre des menus (macOS la teinte selon le thème).
    static func menuBarTemplate() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { rect in
            let scale = rect.width / 64
            drawMark(scale: scale, strokeWidth: 8, stroke: .black, caret: .black)
            return true
        }
        image.isTemplate = true
        return image
    }

    /// Icône d'app : fond vert profond, « s » clair, curseur citron.
    static func appIcon(size: CGFloat = 512) -> NSImage {
        NSImage(size: NSSize(width: size, height: size), flipped: true) { rect in
            let corner = rect.width * 0.225
            NSColor(srgbRed: 0.098, green: 0.180, blue: 0.020, alpha: 1).setFill()
            NSBezierPath(roundedRect: rect, xRadius: corner, yRadius: corner).fill()

            // Le symbole occupe les deux tiers centraux de l'icône.
            let inset = rect.width / 6
            NSGraphicsContext.current?.cgContext.translateBy(x: inset, y: inset)
            drawMark(
                scale: (rect.width - inset * 2) / 64,
                strokeWidth: 6.5,
                stroke: NSColor(srgbRed: 0.965, green: 0.996, blue: 0.906, alpha: 1),
                caret: NSColor(srgbRed: 0.616, green: 0.910, blue: 0.200, alpha: 1)
            )
            return true
        }
    }

    /// Le symbole s'étend de x = 19,8 à 55 sur la grille de 64 : on le décale pour le centrer.
    private static let horizontalCentering: CGFloat = 32 - (19.8 + 55) / 2

    private static func drawMark(scale: CGFloat, strokeWidth: CGFloat, stroke: NSColor, caret: NSColor) {
        var transform = AffineTransform(scale: scale)
        transform.prepend(AffineTransform(translationByX: horizontalCentering, byY: 0))

        let path = NSBezierPath()
        path.move(to: NSPoint(x: 41, y: 19))
        path.curve(to: NSPoint(x: 22.6, y: 19.6), controlPoint1: NSPoint(x: 37.4, y: 14), controlPoint2: NSPoint(x: 25.6, y: 13.4))
        path.curve(to: NSPoint(x: 33.8, y: 30), controlPoint1: NSPoint(x: 19.8, y: 25.4), controlPoint2: NSPoint(x: 27.2, y: 28))
        path.curve(to: NSPoint(x: 41.2, y: 42.4), controlPoint1: NSPoint(x: 40.4, y: 32), controlPoint2: NSPoint(x: 44.4, y: 36.8))
        path.curve(to: NSPoint(x: 21, y: 42.6), controlPoint1: NSPoint(x: 37.8, y: 48.2), controlPoint2: NSPoint(x: 25.8, y: 48.6))
        path.transform(using: transform)
        path.lineWidth = strokeWidth * scale
        path.lineCapStyle = .round
        path.lineJoinStyle = .round

        let caretWidth = strokeWidth > 7 ? 8.0 : 6.0
        let bar = NSBezierPath(
            roundedRect: NSRect(x: 51 - caretWidth / 2, y: 10, width: caretWidth, height: 44),
            xRadius: caretWidth / 2, yRadius: caretWidth / 2
        )
        bar.transform(using: transform)

        stroke.setStroke()
        path.stroke()
        caret.setFill()
        bar.fill()
    }
}
