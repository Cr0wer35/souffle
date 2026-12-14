import AppKit
import Observation
import SouffleCore
import SwiftUI

/// Le bord de l'écran du Notetaker : la carte « Prendre des notes ? » au début d'un appel, la languette d'enregistrement,
/// puis la carte « Compte rendu prêt », au même endroit : le milieu du bord droit, ou la place où on l'a glissée.
/// Panneau non activant : il ne prend jamais le focus, mais se clique (contrairement à la pastille de dictée, T3).
/// Visible sur tous les bureaux et par-dessus une app en plein écran.
@MainActor
final class RecordingPanel {
    /// Le temps de voir que l'enregistrement a commencé, puis de lire qu'une transcription est coupée.
    private static let startVisibleFor: Duration = .seconds(5)
    private static let outageVisibleFor: Duration = .seconds(6)
    /// Une languette qui se replie garde sa fenêtre le temps de l'animation : sinon elle serait coupée net.
    private static let foldingTime: Duration = .milliseconds(250)
    /// La carte « Compte rendu prêt » se retire seule, comme celle d'un appel.
    private static let notesReadyVisibleFor: Duration = .seconds(10)

    let model = RecordingTabModel()
    private let panel: NSPanel
    private let hosting: FirstClickHostingView<RecordingTabView>
    private let container: HoverTrackingView
    private var screen: NSScreen?
    private var placement = EdgePlacement.stored
    private var dragStart: (mouse: NSPoint, origin: NSPoint)?
    private var cardTimeout: Task<Void, Never>?
    private var announcement: Task<Void, Never>?
    private var folding: Task<Void, Never>?
    /// Un enregistrement ou une carte : il y a quelque chose à montrer (`RecordingTabForm` dit si on le montre).
    private var isActive = false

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
        container = HoverTrackingView { [model] inside in model.isHovered = inside }
        hosting.autoresizingMask = [.width, .height]
        container.addSubview(hosting)
        panel.contentView = container

        hosting.rootView = RecordingTabView(model: model) { [weak self] phase in self?.drag(phase) }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil,
                                               queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensChanged() }
        }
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
        let phase: RecordingTabModel.Phase
        switch status {
        // Une carte montrée reste jusqu'à une réponse ou son retrait.
        case .idle, .finished(.deleted):
            if !model.phase.isCard { hide() }
            return
        case .recording: phase = .recording
        case .reconnecting: phase = .reconnecting
        case .paused: phase = .paused
        case .saving: phase = .saving
        case .finished(.saved): phase = .saved
        case .finished(.notSaved): phase = .notSaved
        case .finished(.stopped(let reason)): phase = .stopped(reason: reason)
        }
        let begins = !isActive || model.phase.isCard
        guard begins || phase != model.phase else { return }
        model.phase = phase
        switch phase {
        case .recording where begins: announce(for: Self.startVisibleFor)
        case .reconnecting: announce(for: Self.outageVisibleFor)
        default: endAnnouncement()
        }
        if begins { show() }
    }

    private func announce(for duration: Duration) {
        announcement?.cancel()
        model.isAnnouncing = true
        announcement = Task { [weak self] in
            try? await Task.sleep(for: duration)
            if !Task.isCancelled { self?.model.isAnnouncing = false }
        }
    }

    private func endAnnouncement() {
        announcement?.cancel()
        model.isAnnouncing = false
    }

    private func show() {
        let mouse = NSEvent.mouseLocation
        screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        isActive = true
        update()
    }

    func hide() {
        isActive = false
        endAnnouncement()
        update()
    }

    // MARK: - Taille et position

    /// L'état et le survol changent la taille de la languette, ou la retirent.
    private func followModel() {
        withObservationTracking {
            _ = (model.phase, model.form, model.edge)
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.update()
                self?.followModel()
            }
        }
    }

    private func update() {
        folding?.cancel()
        guard isActive, model.phase.isCard || model.form != .none else {
            panel.orderOut(nil)
            model.isHovered = false
            return
        }
        guard panel.isVisible else {
            layout()
            panel.orderFrontRegardless()
            return
        }
        guard contentSize.width < panel.frame.width || contentSize.height < panel.frame.height else { return layout() }
        folding = Task { [weak self] in
            try? await Task.sleep(for: Self.foldingTime)
            if !Task.isCancelled { self?.layout() }
        }
    }

    /// La taille de ce que le panneau montre, ombre comprise. Sans mise en page d'abord, c'est encore celle de l'état
    /// d'avant ; sans `sizingOptions`, zéro : la carte et la languette étaient ouvertes mais invisibles (2026-12-14).
    var contentSize: CGSize {
        hosting.needsLayout = true
        hosting.layoutSubtreeIfNeeded()
        return hosting.fittingSize
    }

    private func layout() {
        guard let visible = screen?.visibleFrame else { return }
        let size = contentSize
        if size.width < 1 || size.height < 1 { Log.ui.error("Recording tab has no size: nothing shows") }
        container.edge = placement.edge
        panel.setFrame(placement.frame(size: size, inset: EdgeCard.shadowMargin, in: visible), display: true)
    }

    private func screensChanged() {
        if let screen, !NSScreen.screens.contains(screen) { self.screen = NSScreen.main }
        layout()
    }

    /// Le glissement est suivi en coordonnées d'écran : la fenêtre bouge sous le pointeur. Lâchée, la languette rejoint
    /// le bord le plus proche, sur l'écran où elle se trouve.
    private func drag(_ phase: RecordingTabView.DragPhase) {
        let mouse = NSEvent.mouseLocation
        switch phase {
        case .changed:
            folding?.cancel()
            let start = dragStart ?? (mouse, panel.frame.origin)
            dragStart = start
            panel.setFrameOrigin(NSPoint(x: start.origin.x + mouse.x - start.mouse.x, y: start.origin.y + mouse.y - start.mouse.y))
        case .ended:
            dragStart = nil
            screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? screen
            guard let visible = screen?.visibleFrame else { return }
            placement = .nearest(to: panel.frame, in: visible)
            placement.store()
            model.edge = placement.edge
            layout()
        }
    }
}

/// Le premier clic agit tout de suite, même quand Souffle n'est pas l'app active.
private final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Suit l'entrée et la sortie du pointeur même quand Souffle n'est pas actif (app d'accessoire, panneau jamais clé).
/// Seul ce qui est dessiné compte : ni l'ombre, ni la marge qui lui laisse la place.
private final class HoverTrackingView: NSView {
    private let onHover: (Bool) -> Void
    var edge: ScreenEdge = .right {
        didSet { if edge != oldValue { updateTrackingAreas() } }
    }

    private var drawnRect: NSRect {
        let margin = EdgeCard.shadowMargin
        return NSRect(x: edge == .right ? margin : 0, y: margin, width: max(0, bounds.width - margin),
                      height: max(0, bounds.height - 2 * margin))
    }

    init(onHover: @escaping (Bool) -> Void) {
        self.onHover = onHover
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: drawnRect, options: [.mouseEnteredAndExited, .activeAlways],
                                       owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) { onHover(true) }
    override func mouseExited(with event: NSEvent) { onHover(false) }
}
