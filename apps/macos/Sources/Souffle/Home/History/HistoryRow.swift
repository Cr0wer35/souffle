import AppKit
import SouffleCore
import SwiftUI

/// Une dictée : l'heure, le texte entier (sélectionnable), l'app ; « Copier » apparaît au survol.
struct HistoryRow: View {
    let record: DictationRecord
    let hovered: Bool
    /// Ouverte depuis la recherche : fond citron le temps de la repérer.
    var revealed = false
    let onHover: (Bool) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 20) {
            Text(record.date.formatted(date: .omitted, time: .shortened))
                .font(AppFont.font(13)).foregroundStyle(Theme.secondaryText)
                .frame(width: 52, alignment: .leading)
            VStack(alignment: .leading, spacing: 8) {
                Text(record.text ?? (record.words == 1 ? "1 mot" : "\(record.words) mots"))
                    .font(AppFont.font(15)).lineSpacing(4)
                    .foregroundStyle(record.text == nil ? Theme.secondaryText : Theme.ink)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                Text(record.appName ?? "App inconnue")
                    .font(AppFont.font(11, .semibold)).foregroundStyle(Theme.lime950)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Capsule().fill(Theme.lime100))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            copyButton.opacity(hovered && record.text != nil ? 1 : 0)
        }
        .padding(.horizontal, 20).padding(.vertical, 16)
        .background(revealed ? Theme.lime50 : hovered ? Theme.surface : Color.white)
        .contentShape(Rectangle())
        .onHover(perform: onHover)
        .animation(.easeOut(duration: 0.12), value: hovered)
        .animation(.easeOut(duration: 0.4), value: revealed)
    }

    private var copyButton: some View {
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(record.text ?? "", forType: .string)
        } label: {
            Image(systemName: "doc.on.doc").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.secondaryText)
                .frame(width: 28, height: 28)
        }
        .buttonStyle(.plain)
        .help("Copier le texte")
        .accessibilityLabel("Copier le texte")
    }
}
