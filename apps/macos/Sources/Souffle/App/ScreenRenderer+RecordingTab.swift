import SouffleCore
import SwiftUI

extension ScreenRenderer {
    private struct TabState {
        let name: String
        let phase: RecordingTabModel.Phase
        var hovered = false
        var announcing = false
        var size = RecordingTabSize.small
        var edge = ScreenEdge.right

        @MainActor func apply(to model: RecordingTabModel) {
            (model.phase, model.isHovered, model.isAnnouncing) = (phase, hovered, announcing)
            (model.size, model.edge, model.recordedSeconds) = (size, edge, 724)
        }
    }

    /// Le bord de l'écran pendant une réunion : la carte du début d'un appel, puis la languette dans ses états, sur un
    /// fond neutre, collée à son bord.
    static func renderRecordingTab(to directory: URL) throws {
        let states = [
            TabState(name: "offer", phase: .offer(.meet)),
            TabState(name: "start", phase: .recording, announcing: true),
            TabState(name: "pill", phase: .recording),
            TabState(name: "hover", phase: .recording, hovered: true),
            TabState(name: "pill-left", phase: .recording, edge: .left),
            TabState(name: "hover-left", phase: .recording, hovered: true, edge: .left),
            TabState(name: "paused", phase: .paused),
            TabState(name: "paused-hover", phase: .paused, hovered: true),
            TabState(name: "lost", phase: .reconnecting, announcing: true, size: .hidden),
            TabState(name: "lost-pill", phase: .reconnecting),
            TabState(name: "end-question", phase: .endQuestion(stopsAlone: true), size: .hidden),
            TabState(name: "end-question-in-call", phase: .endQuestion(stopsAlone: false), edge: .left),
            TabState(name: "saving", phase: .saving),
            TabState(name: "not-saved", phase: .notSaved, size: .hidden),
            TabState(name: "notes-ready", phase: .notesReady(detail: "42 min · 3 actions")),
            TabState(name: "notes-ready-left", phase: .notesReady(detail: "42 min · 3 actions"), edge: .left),
        ]
        // Le vrai panneau, jamais montré : il prend la taille de chaque état, tout de suite.
        let panel = RecordingPanel()
        for state in states {
            state.apply(to: panel.model)
            let expected = NSHostingController(rootView: RecordingTabView(model: panel.model).fixedSize())
                .sizeThatFits(in: CGSize(width: 1_000, height: 10_000))
            let size = panel.contentSize
            // À un point près : le panneau arrondit aux pixels de l'écran.
            guard expected.height > 2 * EdgeCard.shadowMargin + 1,
                  abs(size.width - expected.width) <= 1, abs(size.height - expected.height) <= 1 else {
                throw WrongPanelSize(state: state.name, size: size, expected: expected)
            }
        }
        for state in states {
            let model = RecordingTabModel()
            state.apply(to: model)
            let view = RecordingTabView(model: model).fixedSize().background(Color(white: 0.86))
            try writePiece(view, name: "recording-tab-\(state.name)", to: directory)
        }
    }

    private struct WrongPanelSize: Error {
        let state: String
        let size: CGSize
        let expected: CGSize
    }
}
