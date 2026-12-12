import CoreGraphics
import Lottie

/// Une image fixe d'une animation Lottie, à un point donné. Sert au rendu des écrans en PNG (ImageRenderer ne
/// dessine pas les vues AppKit) et aux planches de l'outil `--render-animations`.
@MainActor
enum LottieStill {
    static func image(of animation: LottieAnimation, at progress: Double, size: CGSize, scale: CGFloat) -> CGImage? {
        let width = Int(size.width * scale)
        let height = Int(size.height * scale)
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        // Dessinée à la taille de sa composition, puis réduite pour tenir dans `size`, centrée.
        let native = animation.size
        let fit = min(size.width / native.width, size.height / native.height)
        let layer = LottieAnimationLayer(animation: animation, configuration: LottieConfiguration(renderingEngine: .mainThread))
        layer.frame = CGRect(origin: .zero, size: native)
        layer.contentsScale = scale * fit
        layer.currentProgress = progress
        layer.forceDisplayUpdate()
        // Repère de Core Graphics (origine en bas) retourné, puis décalé d'une demi-case :
        // le calque de Lottie se dessine autour de son centre.
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: scale, y: -scale)
        context.translateBy(x: size.width / 2, y: size.height / 2)
        context.scaleBy(x: fit, y: fit)
        layer.render(in: context)
        return context.makeImage()
    }
}
