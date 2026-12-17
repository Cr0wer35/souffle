import AppKit
import SwiftUI

/// Recopie un texte dans le presse-papiers : la même icône à la fin de chaque dictée.
struct CopyTextButton: View {
    let text: String

    var body: some View {
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        } label: {
            LineIconView(icon: .copy).foregroundStyle(Theme.secondaryText)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Copier le texte")
        .accessibilityLabel("Copier le texte")
    }
}
