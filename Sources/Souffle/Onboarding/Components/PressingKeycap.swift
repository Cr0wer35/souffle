import AppKit
import SwiftUI

/// Touche fn qui s'enfonce en boucle.
struct PressingKeycap: View {
    var body: some View {
        PhaseAnimator([false, true]) { pressed in
            Text("fn")
                .font(AppFont.font(18, .semibold))
                .foregroundStyle(Theme.ink)
                .frame(width: 64, height: 56)
                .background(RoundedRectangle(cornerRadius: 12).fill(pressed ? Theme.lime200 : Color.white))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.border))
                .shadow(color: .black.opacity(pressed ? 0.02 : 0.12), radius: pressed ? 1 : 0, y: pressed ? 1 : 4)
                .offset(y: pressed ? 3 : 0)
        } animation: { pressed in
            pressed ? .easeOut(duration: 0.15).delay(0.6) : .easeIn(duration: 0.15).delay(1.6)
        }
    }
}
