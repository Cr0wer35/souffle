import AppKit
import SouffleCore
import SwiftUI

extension ScreenRenderer {
    /// La petite fenêtre d'un appel : la vraie, jamais montrée, dessinée avec son champ de notes et son défilement.
    static func renderCallWindow(to directory: URL) throws {
        let tab = RecordingTabModel()
        (tab.phase, tab.recordedSeconds) = (.recording, 724)
        let call = MeetingSamples.call()
        let window = CallWindow(tab: tab) { call in
            MeetingConversation(meeting: { .init(turns: call.turns, names: [:], userNotes: call.notes, isLive: true) },
                                outline: { .init(isLive: true, written: []) }, answer: { _, write in
                write(MeetingSamples.missed)
                return .whole
            }, keep: { _ in true })
        }
        try draw(window.prepare(call), name: "call-window-notes", to: directory)
        window.model.tab = .live
        try draw(window.prepare(call), name: "call-window-live", to: directory)
        window.model.tab = .questions
        // Vide : la mascotte, une animation, ne se dessine qu'en image fixe.
        window.prepare(call)
        try write(CallWindowView(model: window.model, tab: tab, call: call), name: "call-window-questions", to: directory)
        window.model.conversation?.ask(.missed)
        try draw(window.prepare(call), name: "call-window-question", to: directory)
        tab.phase = .paused
        window.model.tab = .notes
        try draw(window.prepare(LiveCall(id: UUID()) { [] }), name: "call-window-paused-empty", to: directory)
    }

    private static func draw(_ panel: NSPanel, name: String, to directory: URL) throws {
        // Le temps que SwiftUI pose ses vues et défile jusqu'à la fin.
        for _ in 0..<10 {
            panel.contentView?.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        guard let view = panel.contentView, let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            throw CocoaError(.fileWriteUnknown)
        }
        view.cacheDisplay(in: view.bounds, to: image)
        try image.representation(using: .png, properties: [:])?.write(to: directory.appendingPathComponent("\(name).png"))
    }
}
