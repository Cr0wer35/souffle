import AppKit
import SouffleCore

/// Le survol des soulignements, sans tap souris : la position de la souris est relevée toutes les 50 ms, et un
/// moniteur passif voit le défilement. Les deux n'existent que pendant que des soulignements sont affichés.
@MainActor
final class UnderlineHover {
    private static let pollInterval: TimeInterval = 0.05

    /// L'indice du soulignement sous la souris, ou nil quand elle le quitte ; appelé seulement quand il change.
    private let onHover: (Int?) -> Void
    /// Le contenu a défilé : les soulignements ne sont plus à leur place.
    private let onScroll: () -> Void
    /// La souris a quitté le mot pour sa carte : le survol tient tant qu'elle y reste.
    private let keepsHover: () -> Bool
    private var rects: [CGRect?] = []
    private var hovered: Int?
    private var timer: Timer?
    private var monitors: [Any] = []

    init(onHover: @escaping (Int?) -> Void, onScroll: @escaping () -> Void, keepsHover: @escaping () -> Bool) {
        self.onHover = onHover
        self.onScroll = onScroll
        self.keepsHover = keepsHover
    }

    /// `rects` : rectangles d'écran AppKit, un par soulignement, nil pour ceux qui ne sont pas dessinés.
    func start(rects: [CGRect?]) {
        stop()
        self.rects = rects
        timer = Timer.scheduledTimer(withTimeInterval: Self.pollInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.scrolled() }
        }) {
            monitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.scrolled() }
            return event
        }) {
            monitors.append(local)
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
        rects = []
        hovered = nil
    }

    private func poll() {
        let index = CorrectionSpan.index(at: NSEvent.mouseLocation, in: rects)
        guard index != hovered, index != nil || hovered == nil || !keepsHover() else { return }
        hovered = index
        onHover(index)
    }

    private func scrolled() {
        stop()
        onScroll()
    }
}
