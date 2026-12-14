import SwiftUI

/// Réglages › Dictée : les trois gestes de la touche, dessinés.
struct DictationGestures: View {
    /// La touche de dictée choisie.
    let key: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                gesture("Dicter", "Maintenez, parlez, relâchez. Sur un texte sélectionné\u{00A0}: «\u{00A0}plus court\u{00A0}», «\u{00A0}en anglais\u{00A0}».") { Keycap(label: key, pressed: true) }
                gesture("Mains libres", "Deux appuis rapides. Un appui pour finir.") {
                    Keycap(label: key)
                    Keycap(label: key)
                }
                gesture("Commander", "Demandez un texte\u{00A0}: «\u{00A0}écris une relance à Claire\u{00A0}».") {
                    Keycap(label: key, pressed: true)
                    Text("+").font(AppFont.font(13, .semibold)).foregroundStyle(Theme.muted)
                    Keycap(label: "ctrl", pressed: true)
                }
            }
            // Les trois à la hauteur de la plus grande, pas plus.
            .fixedSize(horizontal: false, vertical: true)
            Text("Dites «\u{00A0}nouvelle ligne\u{00A0}» ou «\u{00A0}nouveau paragraphe\u{00A0}» pour aller à la ligne.")
                .font(AppFont.font(12.5)).foregroundStyle(Theme.secondaryText)
        }
    }

    private func gesture(_ title: String, _ detail: String, @ViewBuilder keys: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) { keys() }
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(AppFont.font(13, .semibold)).foregroundStyle(Theme.ink)
                Text(detail).font(AppFont.font(12)).foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: CardCorner.standard).fill(Theme.surface))
        .accessibilityElement(children: .combine)
    }
}
