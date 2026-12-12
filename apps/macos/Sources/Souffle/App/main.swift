import AppKit

// Mode outil, appelé par scripts/bundle.sh : écrit l'iconset puis quitte.
let arguments = CommandLine.arguments
if let flag = arguments.firstIndex(of: "--render-iconset"), arguments.indices.contains(flag + 1) {
    do {
        try IconsetExporter.export(to: URL(fileURLWithPath: arguments[flag + 1]))
        exit(0)
    } catch {
        FileHandle.standardError.write(Data("Iconset export failed: \(error)\n".utf8))
        exit(1)
    }
}

// Outil de développement : planches PNG des animations Lottie (voir AnimationRenderer).
if let flag = arguments.firstIndex(of: "--render-animations"), arguments.indices.contains(flag + 2) {
    do {
        try MainActor.assumeIsolated {
            try AnimationRenderer.render(from: URL(fileURLWithPath: arguments[flag + 2]),
                                         to: URL(fileURLWithPath: arguments[flag + 1]))
        }
        exit(0)
    } catch {
        FileHandle.standardError.write(Data("Animation render failed: \(error)\n".utf8))
        exit(1)
    }
}

// Outil de développement : rendu des écrans en PNG (voir ScreenRenderer).
if let flag = arguments.firstIndex(of: "--render-screens"), arguments.indices.contains(flag + 1) {
    do {
        try MainActor.assumeIsolated { try ScreenRenderer.render(to: URL(fileURLWithPath: arguments[flag + 1])) }
        exit(0)
    } catch {
        FileHandle.standardError.write(Data("Screen render failed: \(error)\n".utf8))
        exit(1)
    }
}

// Point d'entrée : app de barre des menus, sans icône dans le Dock.
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
