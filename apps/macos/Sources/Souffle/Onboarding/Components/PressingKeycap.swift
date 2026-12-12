import AppKit
import SwiftUI

/// Touche de dictée qui s'enfonce en boucle.
struct PressingKeycap: View {
    let label: String

    var body: some View {
        PhaseAnimator([false, true]) { pressed in
            Text(label)
                .font(AppFont.font(18, .semibold))
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, 20)
                .frame(minWidth: 64)
                .frame(height: 56)
                // Ombre sur le fond seul : sur le texte, elle le dédoublerait.
                .background(
                    RoundedRectangle(cornerRadius: 12).fill(pressed ? Theme.lime200 : Color.white)
                        .shadow(color: .black.opacity(pressed ? 0.02 : 0.12), radius: pressed ? 1 : 0, y: pressed ? 1 : 4)
                )
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.border))
                .offset(y: pressed ? 3 : 0)
        } animation: { pressed in
            pressed ? .easeOut(duration: 0.15).delay(0.6) : .easeIn(duration: 0.15).delay(1.6)
        }
    }
}
