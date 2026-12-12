import CoreGraphics

/// Où poser le panneau de suggestion : au-dessus du curseur, en dessous s'il n'y a pas la place, toujours dans l'écran.
/// L'accessibilité donne des rectangles à origine en haut à gauche de l'écran principal ; AppKit place les fenêtres
/// avec une origine en bas à gauche. La conversion se fait ici, une fois.
public enum GhostPlacement {
    /// Un écran en coordonnées AppKit : son cadre et sa partie utile (sans barre des menus ni Dock).
    public struct ScreenFrame: Equatable, Sendable {
        public let frame: CGRect
        public let visibleFrame: CGRect

        public init(frame: CGRect, visibleFrame: CGRect) {
            self.frame = frame
            self.visibleFrame = visibleFrame
        }
    }

    static let gap: CGFloat = 8
    static let cornerMargin: CGFloat = 16

    /// `caret` et `element` en coordonnées d'accessibilité. Sans curseur exploitable, le champ ; sans champ, le coin
    /// haut droit de l'écran principal.
    public static func origin(panelSize: CGSize, caret: CGRect?, element: CGRect?, screens: [ScreenFrame]) -> CGPoint {
        guard let primary = screens.first(where: { $0.frame.origin == .zero }) ?? screens.first else { return .zero }
        if let caret, caret.width > 0 || caret.height > 0 {
            return near(caret, panelSize: panelSize, primary: primary, screens: screens)
        }
        if let element, element.width > 0, element.height > 0 {
            return near(element, panelSize: panelSize, primary: primary, screens: screens)
        }
        let visible = primary.visibleFrame
        return CGPoint(x: visible.maxX - panelSize.width - cornerMargin, y: visible.maxY - panelSize.height - cornerMargin)
    }

    private static func near(_ anchor: CGRect, panelSize: CGSize, primary: ScreenFrame, screens: [ScreenFrame]) -> CGPoint {
        let top = primary.frame.maxY - anchor.minY
        let bottom = primary.frame.maxY - anchor.maxY
        let screen = screens.first { $0.frame.contains(CGPoint(x: anchor.midX, y: top)) } ?? primary
        let visible = screen.visibleFrame

        var y = top + gap
        if y + panelSize.height > visible.maxY {
            y = bottom - panelSize.height - gap
        }
        y = min(max(y, visible.minY + gap), visible.maxY - panelSize.height - gap)
        let x = min(max(anchor.minX, visible.minX + gap), visible.maxX - panelSize.width - gap)
        return CGPoint(x: x, y: y)
    }
}
