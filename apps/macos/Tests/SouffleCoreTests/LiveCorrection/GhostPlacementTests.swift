import CoreGraphics
import Testing
import SouffleCore

@Suite("GhostPlacement")
struct GhostPlacementTests {
    // Écran principal 1440 × 900, barre des menus de 25 pt en haut, Dock de 60 pt en bas.
    private let main = GhostPlacement.ScreenFrame(frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
                                                  visibleFrame: CGRect(x: 0, y: 60, width: 1440, height: 815))
    private let panel = CGSize(width: 300, height: 60)

    @Test("Above the caret, aligned on its left edge")
    func aboveCaret() {
        // Curseur à 400 pt du haut : son haut est à y = 500 en AppKit.
        let caret = CGRect(x: 200, y: 400, width: 2, height: 18)
        let origin = GhostPlacement.origin(panelSize: panel, caret: caret, element: nil, screens: [main])
        #expect(origin == CGPoint(x: 200, y: 508))
    }

    @Test("Below the caret when there is no room above")
    func belowCaret() {
        let caret = CGRect(x: 200, y: 40, width: 2, height: 18) // juste sous la barre des menus
        let origin = GhostPlacement.origin(panelSize: panel, caret: caret, element: nil, screens: [main])
        #expect(origin == CGPoint(x: 200, y: 900 - 58 - 60 - 8))
    }

    @Test("Kept inside the visible frame horizontally")
    func clampedX() {
        let caret = CGRect(x: 1400, y: 400, width: 2, height: 18)
        let origin = GhostPlacement.origin(panelSize: panel, caret: caret, element: nil, screens: [main])
        #expect(origin.x == CGFloat(1440 - 300 - 8))
    }

    @Test("No usable caret: the field; no field: the top-right corner")
    func fallbacks() {
        let element = CGRect(x: 100, y: 300, width: 600, height: 200)
        let fromElement = GhostPlacement.origin(panelSize: panel, caret: .zero, element: element, screens: [main])
        #expect(fromElement == CGPoint(x: 100, y: 608))
        let corner = GhostPlacement.origin(panelSize: panel, caret: nil, element: nil, screens: [main])
        #expect(corner == CGPoint(x: 1440 - 300 - 16, y: 875 - 60 - 16))
    }

    @Test("A caret on a second screen to the right is placed on that screen")
    func secondScreen() {
        let right = GhostPlacement.ScreenFrame(frame: CGRect(x: 1440, y: 0, width: 1920, height: 1080),
                                               visibleFrame: CGRect(x: 1440, y: 0, width: 1920, height: 1055))
        let caret = CGRect(x: 2000, y: 500, width: 2, height: 18)
        let origin = GhostPlacement.origin(panelSize: panel, caret: caret, element: nil, screens: [main, right])
        #expect(origin == CGPoint(x: 2000, y: 408))
    }

    @Test("Accessibility rectangles (top-left origin of the primary screen) become AppKit ones (bottom-left origin)")
    func appKitRect() {
        let ax = CGRect(x: 100, y: 200, width: 40, height: 17)
        #expect(AccessibilityGeometry.appKitRect(ax, primaryHeight: 1_000) == CGRect(x: 100, y: 783, width: 40, height: 17))
    }

    @Test("The primary screen is the one at the origin, else the first; none without screens")
    func primaryScreen() {
        let right = GhostPlacement.ScreenFrame(frame: CGRect(x: 1440, y: 0, width: 1920, height: 1080),
                                               visibleFrame: CGRect(x: 1440, y: 0, width: 1920, height: 1055))
        #expect(AccessibilityGeometry.primary(of: [right, main]) == main)
        #expect(AccessibilityGeometry.primary(of: [right]) == right)
        #expect(AccessibilityGeometry.primary(of: []) == nil)
    }
}
