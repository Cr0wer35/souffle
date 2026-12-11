import AppKit

/// Génère un .iconset à partir du logo, utilisé par scripts/bundle.sh (`Souffle --render-iconset <dossier>`).
/// Ainsi l'icône du Finder vient du même dessin que celle de l'app, sans fichier image à maintenir.
enum IconsetExporter {
    private static let pointSizes = [16, 32, 128, 256, 512]

    static func export(to directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for size in pointSizes {
            for scale in [1, 2] {
                let suffix = scale == 2 ? "@2x" : ""
                let file = directory.appendingPathComponent("icon_\(size)x\(size)\(suffix).png")
                try png(pixels: size * scale).write(to: file)
            }
        }
    }

    /// Grille macOS : l'icône occupe environ 80 % du carré, le reste est une marge transparente.
    private static func png(pixels: Int) throws -> Data {
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else { throw ExportError.bitmap }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        let side = CGFloat(pixels)
        let margin = side * 0.1
        LogoImage.appIcon(size: side - margin * 2)
            .draw(in: NSRect(x: margin, y: margin, width: side - margin * 2, height: side - margin * 2))
        NSGraphicsContext.restoreGraphicsState()

        guard let data = bitmap.representation(using: .png, properties: [:]) else { throw ExportError.png }
        return data
    }

    enum ExportError: Error {
        case bitmap, png
    }
}
