import SwiftUI

/// « Conçu en France », avec un petit drapeau. Montré à deux endroits seulement : la fin des Réglages et
/// l'onboarding. Le citron reste la couleur de la marque ; le drapeau est volontairement petit.
struct MadeInFranceBadge: View {
    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 0) {
                Rectangle().fill(Color(hex: 0x000091))
                Rectangle().fill(Color.white)
                Rectangle().fill(Color(hex: 0xE1000F))
            }
            .frame(width: 16, height: 11)
            .clipShape(RoundedRectangle(cornerRadius: 2.5))
            .overlay(RoundedRectangle(cornerRadius: 2.5).stroke(Theme.border, lineWidth: 0.5))
            Text("Conçu en France").font(AppFont.font(12, .semibold)).foregroundStyle(Theme.lime950)
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(Capsule().fill(Color.white))
        .overlay(Capsule().stroke(Theme.border))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Conçu en France")
    }
}
