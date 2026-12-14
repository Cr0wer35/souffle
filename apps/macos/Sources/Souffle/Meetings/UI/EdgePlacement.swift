import AppKit
import SwiftUI

/// Le bord de l'écran où se tient la languette.
enum ScreenEdge: String {
    case left
    case right

    /// Le côté de l'appel, arrondi et ombré ; l'autre touche le bord.
    var innerSide: Edge.Set { self == .right ? .leading : .trailing }
    var alignment: Alignment { self == .right ? .trailing : .leading }

    /// Arrondie du côté de l'appel seulement : la languette sort du bord.
    func shape(radius: CGFloat) -> UnevenRoundedRectangle {
        self == .right
            ? UnevenRoundedRectangle(topLeadingRadius: radius, bottomLeadingRadius: radius)
            : UnevenRoundedRectangle(bottomTrailingRadius: radius, topTrailingRadius: radius)
    }
}

/// Où se tient la languette : un bord, et une hauteur en fraction de l'écran (0 en bas, 1 en haut), retenus d'une
/// réunion à l'autre. Les cartes et la petite fenêtre de l'appel suivent la même place.
struct EdgePlacement: Equatable {
    var edge: ScreenEdge = .right
    var height = 0.5

    private static let edgeKey = "recordingTabEdge"
    private static let heightKey = "recordingTabPosition"

    static var stored: EdgePlacement {
        let defaults = UserDefaults.standard
        return EdgePlacement(edge: defaults.string(forKey: edgeKey).flatMap(ScreenEdge.init(rawValue:)) ?? .right,
                             height: defaults.object(forKey: heightKey) as? Double ?? 0.5)
    }

    func store() {
        UserDefaults.standard.set(edge.rawValue, forKey: Self.edgeKey)
        UserDefaults.standard.set(height, forKey: Self.heightKey)
    }

    /// `inset` : la marge d'ombre autour de ce qui est dessiné, haut et bas ; elle peut sortir de l'écran. `gap` :
    /// l'écart au bord.
    func frame(size: CGSize, inset: CGFloat, gap: CGFloat = 0, in visible: NSRect) -> NSRect {
        let x = edge == .right ? visible.maxX - gap - size.width : visible.minX + gap
        let y = visible.minY + visible.height * height - size.height / 2
        return NSRect(origin: NSPoint(x: x, y: Self.clamped(y, height: size.height, inset: inset, in: visible)), size: size)
    }

    static func clamped(_ y: CGFloat, height: CGFloat, inset: CGFloat, in visible: NSRect) -> CGFloat {
        max(visible.minY - inset, min(y, visible.maxY + inset - height))
    }

    /// La place la plus proche d'une languette lâchée à `frame`.
    static func nearest(to frame: NSRect, in visible: NSRect) -> EdgePlacement {
        EdgePlacement(edge: frame.midX < visible.midX ? .left : .right,
                      height: visible.height > 0 ? Double((frame.midY - visible.minY) / visible.height) : 0.5)
    }
}
