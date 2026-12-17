import CoreGraphics

/// L'accessibilité donne des rectangles à origine en haut à gauche de l'écran principal ; AppKit place les fenêtres
/// avec une origine en bas à gauche. Le changement de repère et l'écran principal se trouvent ici, une fois.
public enum AccessibilityGeometry {
    /// L'écran principal : celui à l'origine, sinon le premier.
    public static func primary(of screens: [GhostPlacement.ScreenFrame]) -> GhostPlacement.ScreenFrame? {
        screens.first { $0.frame.origin == .zero } ?? screens.first
    }

    /// `primaryHeight` : le haut de l'écran principal en coordonnées AppKit (`frame.maxY`).
    public static func appKitRect(_ accessibilityRect: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: accessibilityRect.minX, y: primaryHeight - accessibilityRect.maxY,
               width: accessibilityRect.width, height: accessibilityRect.height)
    }
}
