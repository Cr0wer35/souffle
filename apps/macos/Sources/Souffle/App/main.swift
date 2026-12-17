import AppKit

let arguments = CommandLine.arguments

/// Un mode outil : `flag` suivi de `count` chemins. Fait son travail, puis quitte.
@MainActor
func runTool(_ flag: String, paths count: Int, _ work: ([URL]) throws -> Void) {
    guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + count) else { return }
    do {
        try work(arguments[(index + 1)...(index + count)].map { URL(fileURLWithPath: $0) })
        exit(0)
    } catch {
        FileHandle.standardError.write(Data("\(flag) failed: \(error)\n".utf8))
        exit(1)
    }
}

// L'iconset de l'app, demandé par scripts/bundle.sh.
runTool("--render-iconset", paths: 1) { try IconsetExporter.export(to: $0[0]) }
// Outils de développement : planches des animations, écrans, pièces du canevas de design.
runTool("--render-animations", paths: 2) { try AnimationRenderer.render(from: $0[1], to: $0[0]) }
runTool("--render-screens", paths: 1) { try ScreenRenderer.render(to: $0[0]) }
runTool("--render-design", paths: 1) { try DesignSheetRenderer.render(to: $0[0]) }

// Outils de développement du Notetaker (voir CaptureProbe) : l'app tourne sans son délégué, donc sans dictée ni
// fenêtre, le temps de la mesure, puis quitte seule. Même environnement que l'app pour les invites système.
var captureProbe: (@MainActor () -> Void)?
if let flag = arguments.firstIndex(of: "--probe-meeting-audio"), arguments.indices.contains(flag + 2),
   let seconds = Int(arguments[flag + 1]) {
    let directory = URL(fileURLWithPath: arguments[flag + 2])
    captureProbe = { CaptureProbe.probeMeetingAudio(seconds: seconds, directory: directory) }
} else if let flag = arguments.firstIndex(of: "--print-call-signals"), arguments.indices.contains(flag + 2),
          let seconds = Int(arguments[flag + 1]) {
    let file = URL(fileURLWithPath: arguments[flag + 2])
    captureProbe = { CaptureProbe.printCallSignals(seconds: seconds, file: file) }
} else {
    captureProbe = nil
}
#if LIVE_CORRECTION_PROBE
if let flag = arguments.firstIndex(of: "--measure-field"), arguments.indices.contains(flag + 1), let seconds = Int(arguments[flag + 1]) {
    captureProbe = { WebFieldProbe.measureAlone(after: seconds) }
}
#endif
if let captureProbe {
    MainActor.assumeIsolated(captureProbe)
    NSApplication.shared.setActivationPolicy(.accessory)
    NSApplication.shared.run()
}

// Point d'entrée : app de barre des menus, sans icône dans le Dock.
let app = NSApplication.shared
SingleInstance.quitIfAlreadyOpen()
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
