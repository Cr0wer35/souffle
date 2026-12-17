import SouffleCore
import SwiftUI

/// Plume › Mots : les mots que Souffle doit écrire exactement.
struct WordsSection: View {
    @Bindable var model: HomeModel

    var body: some View {
        let shown = model.revealedTab == .plume
        VStack(alignment: .leading, spacing: 20) {
            PlumeSection.words.description.reveal(shown)
            newWords.reveal(shown, order: 1)
            if !model.dictionaryWords.isEmpty { words(shown) }
            HeardThenWritten(heard: "On passe à cube ernétesse avec maison verre dié",
                             written: "On passe à *Kubernetes* avec *Maison Verdier*").reveal(shown, order: 2)
            Text("La liste reste sur ce Mac. Elle part avec chaque dictée pour bien écrire vos mots\u{00A0}; les \(PersonalDictionary.maxKeyterms) premiers aident aussi à les reconnaître à l’oreille\(model.keys.areInUse ? ", facturés en plus sur votre clé" : "").")
                .font(AppFont.font(12.5)).foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var newWords: some View {
        HStack(spacing: 12) {
            TextField(text: $model.newWords, prompt: Text.fieldExample("Un nom, une marque, un mot de métier…")) { Text("Nouveau mot") }
                .textFieldStyle(.plain).font(AppFont.font(14))
                .padding(12).background(RoundedRectangle(cornerRadius: 12).fill(Theme.surface))
                .onSubmit(model.addWords)
            Button("Ajouter", action: model.addWords)
                .buttonStyle(PrimaryButtonStyle())
                .disabled(PersonalDictionary.parse(model.newWords).isEmpty)
        }
        .padding(14)
        .surfaceCard()
    }

    private func words(_ shown: Bool) -> some View {
        FlowLayout {
            ForEach(Array(model.dictionaryWords.enumerated()), id: \.element) { index, word in
                let long = word.count > PersonalDictionary.maxKeytermLength
                RemovableChip(text: word, removal: "Retirer ce mot", style: long ? .neutral : .lime) { model.removeWord(word) }
                    .help(long ? "Plus de \(PersonalDictionary.maxKeytermLength) caractères\u{00A0}: bien écrit, mais pas mieux reconnu à l’oreille" : word)
                    .reveal(shown, order: 2 + min(index, 12))
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .animation(Motion.reveal, value: model.dictionaryWords)
    }
}
