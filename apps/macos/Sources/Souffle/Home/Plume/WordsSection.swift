import SouffleCore
import SwiftUI

/// Plume › Mots : les mots que Souffle doit écrire exactement.
struct WordsSection: View {
    @Bindable var model: HomeModel

    var body: some View {
        let shown = model.revealedTab == .plume
        VStack(alignment: .leading, spacing: 20) {
            PlumeSection.words.description.reveal(shown)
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
                                  ? "Plus de 20 caractères\u{00A0}: envoyé à Claude seulement" : word)
                            .reveal(shown, order: 2 + min(index, 12))
                            .transition(.scale(scale: 0.6).combined(with: .opacity))
                    }
                }
            }
        }
    }
}
