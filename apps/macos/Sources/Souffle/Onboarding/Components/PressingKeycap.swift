import SwiftUI

/// Touche de dictée qui s'enfonce en boucle.
struct PressingKeycap: View {
    let label: String

    var body: some View {
        PhaseAnimator([false, true]) { pressed in
            Keycap(label: label, size: .large, pressed: pressed)
        } animation: { pressed in
            pressed ? .easeOut(duration: 0.15).delay(0.6) : .easeIn(duration: 0.15).delay(1.6)
        }
    }
}
