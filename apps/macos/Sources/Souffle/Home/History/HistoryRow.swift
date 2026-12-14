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
                .font(AppFont.font(13)).monospacedDigit().foregroundStyle(Theme.secondaryText)
                .frame(width: 52, alignment: .leading)
            VStack(alignment: .leading, spacing: 8) {
                Text(record.text ?? (record.words == 1 ? "1 mot" : "\(record.words) mots"))
                    .font(AppFont.font(15)).lineSpacing(4)
                    .foregroundStyle(record.text == nil ? Theme.secondaryText : Theme.ink)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                Tag(text: record.appName ?? "App inconnue")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            CopyTextButton(text: record.text ?? "").opacity(hovered && record.text != nil ? 1 : 0)
        }
        .padding(.horizontal, RowDivider.inset).padding(.vertical, 16)
        .background(revealed ? Theme.lime50 : Color.clear)
        .rowBackground(hovered: hovered)
        .contentShape(Rectangle())
        .onHover(perform: onHover)
        .animation(.easeOut(duration: 0.12), value: hovered)
        .animation(.easeOut(duration: 0.4), value: revealed)
    }
}
