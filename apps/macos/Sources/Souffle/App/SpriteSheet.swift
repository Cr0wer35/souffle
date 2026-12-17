import AppKit

/// Une animation en une seule image : ses vues rangées en grille, de gauche à droite puis de haut en bas. Le canevas de
/// design les rejoue en CSS, sans lecteur Lottie.
struct SpriteSheet: Encodable {
    static let columns = 10

    let name: String
    /// Taille d'une vue, en points.
    let width: Int
    let height: Int
    let columns: Int
    let rows: Int
    let seconds: Double

    /// `frames` : des images de même taille, à `OffscreenWindow.scale` pixels par point. La dernière est répétée pour
    /// finir la grille.
    @MainActor
    static func write(_ frames: [CGImage], name: String, framesPerSecond: Double, to directory: URL) throws -> SpriteSheet {
        guard let first = frames.first, let last = frames.last else { throw CocoaError(.fileWriteUnknown) }
        let rows = (frames.count + columns - 1) / columns
        guard let context = CGContext(data: nil, width: first.width * columns, height: first.height * rows, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw CocoaError(.fileWriteUnknown) }
        for index in 0..<(rows * columns) {
            let frame = index < frames.count ? frames[index] : last
            context.draw(frame, in: CGRect(x: index % columns * first.width, y: (rows - 1 - index / columns) * first.height,
                                           width: first.width, height: first.height))
        }
        guard let image = context.makeImage() else { throw CocoaError(.fileWriteUnknown) }
        try ScreenRenderer.save(NSBitmapImageRep(cgImage: image), name: name, to: directory)
        let scale = Int(OffscreenWindow.scale)
        return SpriteSheet(name: name, width: first.width / scale, height: first.height / scale, columns: columns, rows: rows,
                           seconds: Double(rows * columns) / framesPerSecond)
    }
}
