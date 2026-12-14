import AppKit
import Observation
import SouffleCore
import SwiftUI

/// Le bord droit du Notetaker : la carte « Prendre des notes ? » au début d'un appel, la languette d'enregistrement,
/// puis la carte « Compte rendu prêt », au même endroit, centré par défaut et déplaçable le long du bord.
/// Panneau non activant : il ne prend jamais le focus, mais se clique (contrairement à la pastille de dictée, T3).
/// Visible sur tous les bureaux et par-dessus une app en plein écran.
@MainActor
final class RecordingPanel {
    /// Position verticale mémorisée, en fraction de la hauteur utile de l'écran (0 en bas, 1 en haut).
    private static let positionKey = "recordingTabPosition"
    /// La carte « Compte rendu prêt » se retire seule, comme celle d'un appel.
    private static let notesReadyVisibleFor: Duration = .seconds(10)

    let model = RecordingTabModel()
    private let panel: NSPanel
    private let hosting: FirstClickHostingView<RecordingTabView>
    private var screen: NSScreen?
    private var dragStart: (mouseY: CGFloat, originY: CGFloat)?
    private var cardTimeout: Task<Void, Never>?

    init() {
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.useBrandAppearance()
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

        hosting = FirstClickHostingView(rootView: RecordingTabView(model: model))
        // La taille du contenu est lue ici, à chaque changement d'état (`contentSize`) : la fenêtre suit la languette.
        hosting.sizingOptions = [.intrinsicContentSize]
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
        cardTimeout?.cancel()
        model.consentCopied = false
        model.phase = .offer(platform)
        show()
    }

    /// Retire la carte d'un appel si elle est montrée ; la languette d'un enregistrement reste.
    func withdrawOffer() {
        guard case .offer = model.phase else { return }
        hideCard()
    }

    /// Les notes de la réunion qui vient d'être enregistrée sont écrites ; l'appelant ne l'annonce pas pendant un
    /// nouvel enregistrement. Une carte d'appel montrée passe avant.
    func notesReady(detail: String, open: @escaping () -> Void) {
        guard !isOffering else { return }
        model.onOpenNotes = { [weak self] in
            self?.hideCard()
            open()
        }
        model.phase = .notesReady(detail: detail)
        show()
        cardTimeout?.cancel()
        cardTimeout = Task { [weak self] in
            try? await Task.sleep(for: Self.notesReadyVisibleFor)
            guard !Task.isCancelled, let self, case .notesReady = self.model.phase else { return }
            self.hideCard()
        }
    }

    private var isOffering: Bool {
        if case .offer = model.phase { true } else { false }
    }

    private func hideCard() {
        cardTimeout?.cancel()
        hide()
        model.phase = .recording
    }

    /// Relie les boutons de la carte d'un appel ; « Enregistrer » donne le service proposé.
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
        model.onCopyConsent = { [weak self] in
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(CallOfferCard.consentMessage, forType: .string)
            self?.model.consentCopied = true
        }
    }

    private func apply(_ status: MeetingRecorder.Status, recordedSeconds: Double) {
        model.recordedSeconds = recordedSeconds
        switch status {
        case .idle:
            // Une carte montrée reste jusqu'à une réponse ou son retrait.
            if model.phase.isCard { return }
            hide()
            return
        case .recording: model.phase = .recording
        case .reconnecting: model.phase = .reconnecting
        case .paused: model.phase = .paused
        case .saving: model.phase = .saving
        case .finished(.saved): model.phase = .saved
        case .finished(.notSaved): model.phase = .notSaved
        case .finished(.deleted):
            if model.phase.isCard { return }
            hide()
            return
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

    /// La taille de ce que le panneau montre. Sans mise en page d'abord, c'est encore celle de l'état d'avant ; sans
    /// `sizingOptions`, zéro : la carte et la languette étaient ouvertes mais invisibles (2026-12-14).
    var contentSize: CGSize {
        hosting.needsLayout = true
        hosting.layoutSubtreeIfNeeded()
        return hosting.fittingSize
    }

    private func layout() {
        guard let visible = screen?.visibleFrame else { return }
        let size = contentSize
        if size.width < 1 || size.height < 1 { Log.ui.error("Recording tab has no size: nothing shows") }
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
