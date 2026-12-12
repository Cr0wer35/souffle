import SouffleCore
import SwiftUI

/// Dictionnaire : les mots que Souffle doit écrire exactement.
struct DictionaryPane: View {
    @Bindable var model: HomeModel

    var body: some View {
        let shown = model.revealedTab == .dictionary
        VStack(alignment: .leading, spacing: 20) {
            PaneHeader(title: "Dictionnaire",
                       subtitle: "Noms propres, marques, jargon : Souffle les écrit exactement ainsi. Envoyés à ElevenLabs (50 mots au plus, facturés en plus) et à Claude ; la liste reste sur ce Mac.")
                .reveal(shown)
            TextField("Souffle, Angel Start, Kubernetes…", text: $model.dictionaryText, axis: .vertical)
                .textFieldStyle(.plain)
                .font(AppFont.font(14))
                .lineLimit(3...6)
                .padding(14)
                .surfaceCard()
                .reveal(shown, order: 1)
            Text("Séparez les mots par des virgules ou des retours à la ligne.")
                .font(AppFont.font(12.5)).foregroundStyle(Theme.secondaryText)
            let words = model.dictionaryWords
            if !words.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 8, alignment: .leading)], alignment: .leading, spacing: 8) {
                    ForEach(Array(words.enumerated()), id: \.element) { index, word in
                        Text(word)
                            .font(AppFont.font(13, .medium)).foregroundStyle(Theme.lime950)
                            .lineLimit(1)
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(Capsule().fill(word.count > PersonalDictionary.maxKeytermLength ? Theme.surface : Theme.lime100))
                            .help(word.count > PersonalDictionary.maxKeytermLength
                                  ? "Plus de 20 caractères : envoyé à Claude seulement" : word)
                            .reveal(shown, order: 2 + min(index, 12))
                            .transition(.scale(scale: 0.6).combined(with: .opacity))
                    }
                }
            }
        }
    }
}
