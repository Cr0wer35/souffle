import AppKit

/// Le logo : un « s » d'un seul trait suivi d'un curseur, sur une grille 64 × 64.
enum LogoImage {
    static func menuBarTemplate() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: true) { rect in
            let scale = rect.width / 64
            let transform = AffineTransform(scale: scale)

            let stroke = NSBezierPath()
            stroke.move(to: NSPoint(x: 41, y: 19))
            stroke.curve(to: NSPoint(x: 22.6, y: 19.6), controlPoint1: NSPoint(x: 37.4, y: 14), controlPoint2: NSPoint(x: 25.6, y: 13.4))
            stroke.curve(to: NSPoint(x: 33.8, y: 30), controlPoint1: NSPoint(x: 19.8, y: 25.4), controlPoint2: NSPoint(x: 27.2, y: 28))
            stroke.curve(to: NSPoint(x: 41.2, y: 42.4), controlPoint1: NSPoint(x: 40.4, y: 32), controlPoint2: NSPoint(x: 44.4, y: 36.8))
            stroke.curve(to: NSPoint(x: 21, y: 42.6), controlPoint1: NSPoint(x: 37.8, y: 48.2), controlPoint2: NSPoint(x: 25.8, y: 48.6))
            stroke.lineWidth = 8
            stroke.lineCapStyle = .round
            stroke.lineJoinStyle = .round
            stroke.transform(using: transform)
            stroke.lineWidth = 8 * scale

            let caret = NSBezierPath(roundedRect: NSRect(x: 47, y: 10, width: 8, height: 44), xRadius: 4, yRadius: 4)
            caret.transform(using: transform)

            NSColor.black.setStroke()
            NSColor.black.setFill()
            stroke.stroke()
            caret.fill()
            return true
        }
        image.isTemplate = true
        return image
    }
}
