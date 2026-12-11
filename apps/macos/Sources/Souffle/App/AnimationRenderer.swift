import AppKit
import Lottie

/// Outil de développement : `Souffle --render-animations <sortie> <dossier des JSON>`.
/// Décode chaque animation (échoue bruyamment si un fichier est invalide) et en dessine quelques images en PNG.
@MainActor
enum AnimationRenderer {
    private static let progressSteps: [Double] = [0, 0.25, 0.5, 0.75, 1]

    static func render(from source: URL, to output: URL) throws {
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let files = try FileManager.default.contentsOfDirectory(at: source, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        guard !files.isEmpty else { throw CocoaError(.fileReadNoSuchFile) }

        for file in files {
            guard let animation = LottieAnimation.filepath(file.path) else {
                throw CocoaError(.fileReadCorruptFile, userInfo: [NSFilePathErrorKey: file.path])
            }
            let name = file.deletingPathExtension().lastPathComponent
            try write(sheetOf: animation, to: output.appendingPathComponent("\(name).png"))
        }
    }

    /// Une planche : les images de l'animation côte à côte, sur fond blanc.
    private static func write(sheetOf animation: LottieAnimation, to url: URL) throws {
        let cell = CGSize(width: 200, height: 200)
        let scale: CGFloat = 2
        let width = Int(cell.width * CGFloat(progressSteps.count) * scale)
        let height = Int(cell.height * scale)
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw CocoaError(.fileWriteUnknown)
        }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))

        for (index, progress) in progressSteps.enumerated() {
            let layer = LottieAnimationLayer(animation: animation, configuration: LottieConfiguration(renderingEngine: .mainThread))
            layer.frame = CGRect(origin: .zero, size: cell)
            layer.contentsScale = scale
            layer.currentProgress = progress
            layer.forceDisplayUpdate()
            context.saveGState()
            // Repère de Core Graphics (origine en bas) retourné, puis décalé d'une demi-case :
            // le calque de Lottie se dessine autour de son centre.
            context.translateBy(x: CGFloat(index) * cell.width * scale, y: CGFloat(height))
            context.scaleBy(x: scale, y: -scale)
            context.translateBy(x: cell.width / 2, y: cell.height / 2)
            layer.render(in: context)
            context.restoreGState()
        }
        guard let image = context.makeImage(),
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try png.write(to: url)
    }
}
