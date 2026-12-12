import AppKit
import SwiftUI

/// Arcs fins des maquettes, en bas à droite.
struct DecorativeArcs: View {
    var body: some View {
        GeometryReader { geometry in
            let center = CGPoint(x: geometry.size.width + 40, y: geometry.size.height + 60)
            ZStack {
                Circle().fill(Theme.lime200.opacity(0.55)).frame(width: 300, height: 300).position(center)
                Circle().stroke(Theme.lime400.opacity(0.35), lineWidth: 1.5).frame(width: 440, height: 440).position(center)
                Circle().stroke(Theme.lime200, lineWidth: 1.5).frame(width: 600, height: 600).position(center)
            }
        }
        .allowsHitTesting(false)
    }
}
