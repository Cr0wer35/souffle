import AppKit
import SouffleCore

/// Les lignes du Notetaker dans le menu de Souffle, sous « Ouvrir Souffle » : « Enregistrer une réunion », ou, pendant
/// un enregistrement, son temps et ses gestes. Languette masquée, tout se fait d'ici.
@MainActor
final class RecordingMenu: NSObject {
    var onStart: () -> Void = {}
    var onOpenWindow: () -> Void = {}

    private weak var menu: NSMenu?
    private let recorder: MeetingRecorder
    private let start = NSMenuItem(title: "Enregistrer une réunion", action: #selector(startRecording), keyEquivalent: "")
    private let time = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let notes = NSMenuItem(title: "Mes notes", action: #selector(openWindow), keyEquivalent: "")
    private let pause = NSMenuItem(title: "", action: #selector(togglePause), keyEquivalent: "")
    private let stop = NSMenuItem(title: "Arrêter l’enregistrement", action: #selector(stopRecording), keyEquivalent: "")

    init(menu: NSMenu?, recorder: MeetingRecorder) {
        self.menu = menu
        self.recorder = recorder
        super.init()
        guard let menu else { return }
        for (offset, item) in items.enumerated() {
            item.target = self
            menu.insertItem(item, at: 1 + offset)
        }
        refresh()
    }

    private var items: [NSMenuItem] { [start, time, notes, pause, stop] }

    /// Relu à chaque ouverture du menu.
    func refresh() {
        let isRecording = recorder.isRecording, isPaused = recorder.status == .paused
        start.isHidden = isRecording
        for item in [time, notes, pause, stop] { item.isHidden = !isRecording }
        time.title = "\(isPaused ? "En pause" : "Enregistrement") · \(MeetingClock.label(Int(recorder.recordedSeconds * 1000)))"
        pause.title = isPaused ? "Reprendre" : "Mettre en pause"
    }

    func remove() {
        items.forEach { menu?.removeItem($0) }
    }

    @objc private func startRecording() { onStart() }
    @objc private func openWindow() { onOpenWindow() }
    @objc private func togglePause() { recorder.status == .paused ? recorder.resume() : recorder.pause() }
    @objc private func stopRecording() { recorder.stop() }
}
