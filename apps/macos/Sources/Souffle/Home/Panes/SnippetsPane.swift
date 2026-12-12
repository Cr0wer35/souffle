import SouffleCore
import SwiftUI

/// Raccourcis : une courte phrase dite, un long texte collé.
struct SnippetsPane: View {
    @Bindable var model: HomeModel

    var body: some View {
        let shown = model.revealedTab == .snippets
        VStack(alignment: .leading, spacing: 20) {
            PaneHeader(title: "Raccourcis",
                       subtitle: "Dites « mon LinkedIn » : Souffle colle l’adresse complète. Pour un e-mail, une signature, un prompt que vous tapez souvent.")
                .reveal(shown)
            newSnippet.reveal(shown, order: 1)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(model.snippets) { snippet in
                        SnippetRow(snippet: snippet) { model.removeSnippet(snippet) }
                        if snippet.id != model.snippets.last?.id { SettingDivider() }
                    }
                }
                .surfaceCard()
                .opacity(model.snippets.isEmpty ? 0 : 1)
                .animation(Motion.reveal, value: model.snippets)
                .reveal(shown, order: 2)
            }
            .scrollIndicators(.never)
        }
    }

    private var newSnippet: some View {
        HStack(alignment: .top, spacing: 12) {
            TextField("Quand je dis…", text: $model.newSnippetTrigger)
                .textFieldStyle(.plain).font(AppFont.font(14))
                .padding(12).background(RoundedRectangle(cornerRadius: 12).fill(Theme.surface))
                .frame(width: 200)
            TextField("…coller ce texte", text: $model.newSnippetExpansion, axis: .vertical)
                .textFieldStyle(.plain).font(AppFont.font(14))
                .lineLimit(1...4)
                .padding(12).background(RoundedRectangle(cornerRadius: 12).fill(Theme.surface))
            Button("Ajouter", action: model.addSnippet)
                .buttonStyle(PrimaryButtonStyle(accent: true))
                .disabled(!model.canAddSnippet)
                .opacity(model.canAddSnippet ? 1 : 0.45)
        }
        .padding(14)
        .surfaceCard()
    }
}

private struct SnippetRow: View {
    let snippet: Snippet
    let remove: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text("« \(snippet.trigger) »").font(AppFont.font(14, .semibold)).frame(width: 180, alignment: .leading)
            Image(systemName: "arrow.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.muted)
            Text(snippet.expansion).font(AppFont.font(14)).foregroundStyle(Theme.secondaryText).lineLimit(2)
            Spacer(minLength: 8)
            Button(action: remove) {
                Image(systemName: "trash").font(.system(size: 12)).foregroundStyle(Theme.secondaryText)
            }
            .buttonStyle(.plain)
            .help("Supprimer")
        }
        .padding(.horizontal, 18).padding(.vertical, 14)
    }
}
