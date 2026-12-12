import AppKit
import Observation
import SouffleCore
import SwiftUI

/// Le bord droit du Notetaker : la carte « Prendre des notes ? » au début d'un appel, puis la languette
/// d'enregistrement, au même endroit, centrée par défaut et déplaçable le long du bord.
/// Panneau non activant : il ne prend jamais le focus, mais se clique (contrairement à la pastille de dictée, T3).
/// Visible sur tous les bureaux et par-dessus une app en plein écran.
@MainActor
final class RecordingPanel {
    /// Position verticale mémorisée, en fraction de la hauteur utile de l'écran (0 en bas, 1 en haut).
    private static let positionKey = "recordingTabPosition"

    let model = RecordingTabModel()
    private let panel: NSPanel
    private let hosting: FirstClickHostingView<RecordingTabView>
    private var screen: NSScreen?
    private var dragStart: (mouseY: CGFloat, originY: CGFloat)?

    init() {
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

        hosting = FirstClickHostingView(rootView: RecordingTabView(model: model))
        // Taille calculée ici, à chaque changement d'état : la fenêtre suit la languette.
        hosting.sizingOptions = []
        let container = HoverTrackingView { [model] inside in model.isHovered = inside }
        hosting.autoresizingMask = [.width, .height]
        container.addSubview(hosting)
        panel.contentView = container

        hosting.rootView = RecordingTabView(model: model) { [weak self] phase in self?.drag(phase) }
        followModel()
    }

    /// Montre la languette pendant un enregistrement, avec son état et son temps, et relie ses boutons.
    func follow(_ recorder: MeetingRecorder) {
        model.onPause = { [weak recorder] in recorder?.pause() }
        model.onResume = { [weak recorder] in recorder?.resume() }
        model.onStop = { [weak recorder] in recorder?.stop() }
        observe(recorder)
    }

    private func observe(_ recorder: MeetingRecorder) {
        withObservationTracking {
            apply(recorder.status, recordedSeconds: recorder.recordedSeconds)
        } onChange: { [weak self, weak recorder] in
            Task { @MainActor in
                guard let self, let recorder else { return }
                self.observe(recorder)
            }
        }
    }

    /// La carte d'un appel qui commence ; ses boutons sont reliés par `follow(offers:)`.
    func offer(_ platform: CallPlatform) {
        model.phase = .offer(platform)
        show()
    }

    /// Retire la carte si elle est montrée ; la languette d'un enregistrement reste.
    func withdrawOffer() {
        guard case .offer = model.phase else { return }
        hide()
        model.phase = .recording
    }

    /// Relie les boutons de la carte ; « Enregistrer » donne le service proposé.
    func follow(offers onRecord: @escaping (CallPlatform) -> Void, decline onDecline: @escaping () -> Void) {
        model.onRecordOffer = { [weak self] in
            guard let self, case .offer(let platform) = model.phase else { return }
            withdrawOffer()
            onRecord(platform)
        }
        model.onDeclineOffer = { [weak self] in
            self?.withdrawOffer()
            onDecline()
        }
    }

    private func apply(_ status: MeetingRecorder.Status, recordedSeconds: Double) {
        model.recordedSeconds = recordedSeconds
        switch status {
        case .idle:
            // Une carte montrée reste jusqu'à une réponse ou son retrait.
            if case .offer = model.phase { return }
            hide()
            return
        case .recording: model.phase = .recording
        case .reconnecting: model.phase = .reconnecting
        case .paused: model.phase = .paused
        case .finished(.saved): model.phase = .saved
        case .finished(.stopped(let reason)): model.phase = .stopped(reason: reason)
        }
        if !panel.isVisible { show() }
    }

    func show() {
        let mouse = NSEvent.mouseLocation
        screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        layout()
        panel.orderFrontRegardless()
    }

    func hide() {
        panel.orderOut(nil)
        model.isHovered = false
    }

    // MARK: - Taille et position

    /// Le survol et l'état changent la hauteur de la languette : la fenêtre est remise à sa taille, au même endroit.
    private func followModel() {
        withObservationTracking {
            _ = model.phase
            _ = model.isHovered
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.layout()
                self?.followModel()
            }
        }
    }

    private func layout() {
        guard let visible = screen?.visibleFrame else { return }
        let size = hosting.fittingSize
        let fraction = UserDefaults.standard.object(forKey: Self.positionKey) as? Double ?? 0.5
        let centreY = visible.minY + visible.height * fraction
        let origin = NSPoint(x: visible.maxX - size.width, y: clampedOriginY(centreY - size.height / 2, height: size.height))
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
    }

    private func clampedOriginY(_ y: CGFloat, height: CGFloat) -> CGFloat {
        guard let visible = screen?.visibleFrame else { return y }
        return min(max(y, visible.minY), visible.maxY - height)
    }

    /// Glissement vertical seulement, suivi en coordonnées d'écran : la fenêtre bouge sous le pointeur.
    private func drag(_ phase: RecordingTabView.DragPhase) {
        let mouseY = NSEvent.mouseLocation.y
        switch phase {
        case .changed:
            let start = dragStart ?? (mouseY, panel.frame.origin.y)
            dragStart = start
            let y = clampedOriginY(start.originY + mouseY - start.mouseY, height: panel.frame.height)
            panel.setFrameOrigin(NSPoint(x: panel.frame.origin.x, y: y))
        case .ended:
            dragStart = nil
            guard let visible = screen?.visibleFrame, visible.height > 0 else { return }
            UserDefaults.standard.set(Double((panel.frame.midY - visible.minY) / visible.height), forKey: Self.positionKey)
        }
    }
}

/// Le premier clic agit tout de suite, même quand Souffle n'est pas l'app active.
private final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Suit l'entrée et la sortie du pointeur même quand Souffle n'est pas actif (app d'accessoire, panneau jamais clé).
private final class HoverTrackingView: NSView {
    private let onHover: (Bool) -> Void

    init(onHover: @escaping (Bool) -> Void) {
        self.onHover = onHover
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) { onHover(true) }
    override func mouseExited(with event: NSEvent) { onHover(false) }
}
