import SwiftUI

extension ScreenRenderer {
    /// Le bord droit d'une réunion : la carte du début d'un appel, puis la languette dans ses états, sur un
    /// fond d'écran neutre, collée à droite.
    static func renderRecordingTab(to directory: URL) throws {
        let states: [(name: String, phase: RecordingTabModel.Phase, hovered: Bool)] = [
            ("offer", .offer(.meet), false), ("rest", .recording, false), ("hover", .recording, true),
            ("paused", .paused, false), ("saving", .saving, false), ("not-saved", .notSaved, false),
            ("notes-ready", .notesReady(detail: "42 min · 3 actions"), false),
        ]
        // Le vrai panneau, jamais montré : il prend la taille de chaque état, tout de suite.
        let panel = RecordingPanel()
        for state in states {
            panel.model.phase = state.phase
            panel.model.isHovered = state.hovered
            let expected = NSHostingController(rootView: RecordingTabView(model: panel.model))
                .sizeThatFits(in: CGSize(width: 1_000, height: 10_000))
            let size = panel.contentSize
            // À un point près : le panneau arrondit aux pixels de l'écran.
            guard expected.height > 1, abs(size.width - expected.width) < 1, abs(size.height - expected.height) < 1 else {
                throw WrongPanelSize(state: state.name, size: size, expected: expected)
            }
        }
        for state in states {
            let model = RecordingTabModel()
            model.phase = state.phase
            model.isHovered = state.hovered
            model.recordedSeconds = 724
            let view = RecordingTabView(model: model)
                .padding(.vertical, 40)
                .padding(.leading, 40)
                .background(Color(white: 0.86))
            try write(view, name: "recording-tab-\(state.name)", to: directory)
        }
    }

    private struct WrongPanelSize: Error {
        let state: String
        let size: CGSize
        let expected: CGSize
    }
}
