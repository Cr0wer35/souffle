import AppKit
import Lottie
import SouffleCore
import SwiftUI

/// Outil de développement : `Souffle --render-design <dossier> <symboles.txt>` dessine ce que les écrans ne montrent pas
/// seuls, pour le canevas de design (`make canvas`) : composants, logo, symboles, animations et pastille en mouvement.
/// `sprites.json` décrit les animations.
@MainActor
enum DesignSheetRenderer {
    static func render(to directory: URL, symbols: URL) throws {
        AppFont.registerBundledFonts()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try renderComponents(to: directory)
        try renderLogo(to: directory)
        try renderSymbols(String(contentsOf: symbols, encoding: .utf8).split(separator: "\n").map(String.init), to: directory)
        let sprites = try SouffleAnimation.allCases.map { try animationSprite($0, to: directory) } + pillSprites(to: directory)
            + CorrectionMode.offered.map { try correctionSprite($0, to: directory) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(sprites).write(to: directory.appendingPathComponent("sprites.json"))
    }

    // MARK: - Logo et symboles

    private static func renderLogo(to directory: URL) throws {
        for (name, image) in [("app-icon", LogoImage.appIcon(size: 160)), ("menu-bar", LogoImage.menuBarTemplate(size: 72)),
                              ("menu-bar-recording", LogoImage.menuBarRecording(size: 72))] {
            try ScreenRenderer.write(Image(nsImage: image), name: "logo-\(name)", to: directory)
        }
    }

    /// Un fichier par symbole de macOS utilisé dans l'app. Un nom qui n'en est pas un est ignoré.
    private static func renderSymbols(_ names: [String], to directory: URL) throws {
        for name in names where NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil {
            let symbol = Image(systemName: name).font(.system(size: 20, weight: .medium)).foregroundStyle(Theme.ink)
            try ScreenRenderer.writePiece(symbol.frame(width: 40, height: 40), name: "symbol-\(name)", to: directory)
        }
    }

    // MARK: - Animations

    /// Images par seconde des grandes animations. Les icônes, très courtes, gardent leurs 60.
    private static let framesPerSecond = 30.0
    /// Une animation jouée une fois reste sur sa dernière image avant de recommencer.
    private static let holdSeconds = 1.2

    private static func animationSprite(_ animation: SouffleAnimation, to directory: URL) throws -> SpriteSheet {
        guard let loaded = animation.animation else {
            throw CocoaError(.fileReadNoSuchFile, userInfo: [NSFilePathErrorKey: animation.rawValue])
        }
        let isIcon = animation.rawValue.hasPrefix("icon-")
        let rate = isIcon ? loaded.framerate : framesPerSecond
        let size = isIcon ? CGSize(width: 44, height: 44) : CGSize(width: 120, height: 120)
        let count = Int((loaded.duration * rate).rounded())
        var frames: [CGImage] = []
        for index in 0..<count {
            // Une boucle s'arrête avant sa dernière image, la même que la première.
            let progress = Double(index) / Double(animation.loops ? count : count - 1)
            guard let frame = LottieStill.image(of: loaded, at: progress, size: size, scale: OffscreenWindow.scale) else {
                throw CocoaError(.fileWriteUnknown)
            }
            frames.append(frame)
        }
        if !animation.loops { frames += Array(repeating: frames[count - 1], count: Int(holdSeconds * rate)) }
        return try SpriteSheet.write(frames, name: "animation-\(animation.rawValue)", framesPerSecond: rate, to: directory)
    }

    /// La démonstration d'un mode de correction (Réglages › Correction), du début à la fin de sa boucle.
    private static func correctionSprite(_ mode: CorrectionMode, to directory: URL) throws -> SpriteSheet {
        let rate = 15.0
        let frames = try (0..<Int((CorrectionDemoMoment.length * rate).rounded())).map { index in
            let scene = CorrectionScene(mode: mode, hint: mode == .onDemand ? .gesture(.rightOption) : .tab,
                                        moment: .init(at: Double(index) / rate))
            return try image(of: scene.padding(12).frame(width: 240, height: 130, alignment: .topLeading))
        }
        return try SpriteSheet.write(frames, name: "correction-\(mode)", framesPerSecond: rate, to: directory)
    }

    private static func image(of view: some View) throws -> CGImage {
        let renderer = ImageRenderer(content: view)
        renderer.scale = OffscreenWindow.scale
        guard let image = renderer.cgImage else { throw CocoaError(.fileWriteUnknown) }
        return image
    }

    // MARK: - Pastille

    /// La pastille suit l'heure réelle : elle est dessinée au rythme de l'écran, comme dans l'app.
    private static func pillSprites(to directory: URL) throws -> [SpriteSheet] {
        let phases: [(name: String, phase: PillModel.Phase, seconds: Double)] = [
            ("listening", .listening(handsFree: false), 2.6), ("hands-free", .listening(handsFree: true), 2.6),
            ("command", .listening(handsFree: false, command: true), 2.6), ("processing", .processing, 2.6),
            ("inserted", .inserted(words: 12), 1.6), ("warning", .warning("Micro occupé par une autre app"), 1.0 / framesPerSecond),
        ]
        return try phases.map { name, phase, seconds in
            let model = PillModel()
            model.phase = phase
            let start = PillModel.now
            let frames = try (0..<Int((seconds * framesPerSecond).rounded())).map { index in
                let moment = Double(index) / framesPerSecond
                RunLoop.main.run(until: Date().addingTimeInterval(max(0, start + moment - PillModel.now)))
                if case .listening = phase { model.push(level: speechLevel(at: moment)) }
                return try image(of: PillView(model: model).frame(width: 310, height: 104))
            }
            return try SpriteSheet.write(frames, name: "pill-\(name)", framesPerSecond: framesPerSecond, to: directory)
        }
    }

    /// Une voix d'exemple : des syllabes, et une respiration au milieu.
    private static func speechLevel(at time: Double) -> Float {
        let breath = time > 1.9 && time < 2.4
        return breath ? 0.04 : Float(0.25 + 0.6 * abs(sin(time * 5.1)) * (0.6 + 0.4 * sin(time * 1.7)))
    }
}

private extension SouffleAnimation {
    /// Jouée en boucle dans l'app ; les autres une seule fois.
    var loops: Bool { [.mascotIdle, .mascotSleepy, .mascotWriting, .flame].contains(self) }
}
