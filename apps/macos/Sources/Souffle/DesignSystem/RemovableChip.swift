import SwiftUI

/// Un mot choisi par l'utilisateur, et la croix qui le retire.
struct RemovableChip: View {
    let text: String
    /// Ce que fait la croix, en mots.
    let removal: String
    var style = Tag.Style.lime
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Text(text).font(AppFont.font(13, .medium)).foregroundStyle(Theme.lime950).lineLimit(1)
            Button(action: remove) {
                LineIconView(icon: .close, size: 12, weight: 2.6).foregroundStyle(Theme.secondaryText)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(removal)
            .accessibilityLabel("\(removal)\u{00A0}: \(text)")
        }
        .padding(.leading, 12).padding(.trailing, 10).padding(.vertical, 6)
        .background(Capsule().fill(style.fill))
    }
}

/// Une idée toute prête, ajoutée d'un clic.
struct IdeaChip: View {
    let text: String
    let add: () -> Void

    var body: some View {
        Button(action: add) {
            Text("+ \(text)").font(AppFont.font(12.5, .medium)).foregroundStyle(Theme.lime950)
                .padding(.horizontal, 12).frame(height: 28)
                .background(Capsule().fill(Theme.lime100))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Ajouter\u{00A0}: \(text)")
    }
}
