import SouffleCore
import SwiftUI

/// Plume › Raccourcis : une courte phrase dite, un long texte collé.
struct ShortcutsSection: View {
    @Bindable var model: HomeModel

    var body: some View {
        let shown = model.revealedTab == .plume
        VStack(alignment: .leading, spacing: 20) {
            PlumeSection.shortcuts.description.reveal(shown)
            newSnippet.reveal(shown, order: 1)
            if model.snippets.isEmpty {
                ideas.reveal(shown, order: 2)
                HeardThenWritten(heard: "Voilà mon LinkedIn", written: "Voilà *linkedin.com/in/claire-morel*").reveal(shown, order: 3)
            }
            ScrollView {
                RowGroup {
                    ForEach(model.snippets) { snippet in
                        SnippetRow(snippet: snippet) { model.removeSnippet(snippet) }
                        if snippet.id != model.snippets.last?.id { RowDivider() }
                    }
                }
                .opacity(model.snippets.isEmpty ? 0 : 1)
                .animation(Motion.reveal, value: model.snippets)
                .reveal(shown, order: 2)
            }
            .scrollIndicators(.never)
        }
    }

    /// Pour commencer : la phrase à dire, il reste à coller le texte.
    private var ideas: some View {
        FlowLayout {
            ForEach(["Mon e-mail", "Mon adresse", "Ma signature", "Mon LinkedIn", "Mon numéro"], id: \.self) { idea in
                IdeaChip(text: idea) { model.newSnippetTrigger = idea.prefix(1).lowercased() + idea.dropFirst() }
            }
        }
    }

    private var newSnippet: some View {
        HStack(alignment: .top, spacing: 12) {
            TextField(text: $model.newSnippetTrigger, prompt: Text.fieldExample("Quand je dis…")) { Text("Quand je dis") }
                .textFieldStyle(.plain).font(AppFont.font(14))
                .padding(12).background(RoundedRectangle(cornerRadius: 12).fill(Theme.surface))
                .frame(width: 200)
            TextField(text: $model.newSnippetExpansion, prompt: Text.fieldExample("…coller ce texte"), axis: .vertical) { Text("Coller ce texte") }
                .textFieldStyle(.plain).font(AppFont.font(14))
                .lineLimit(1...4)
                .padding(12).background(RoundedRectangle(cornerRadius: 12).fill(Theme.surface))
            Button("Ajouter", action: model.addSnippet)
                .buttonStyle(PrimaryButtonStyle())
                .disabled(!model.canAddSnippet)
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
            Text("«\u{00A0}\(snippet.trigger)\u{00A0}»").font(AppFont.font(14, .semibold)).frame(width: 180, alignment: .leading)
            LineIconView(icon: .arrowRight, size: 14).foregroundStyle(Theme.muted).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 2 }
            Text(snippet.expansion).font(AppFont.font(14)).foregroundStyle(Theme.secondaryText).lineLimit(2)
            Spacer(minLength: 8)
            Button(action: remove) {
                LineIconView(icon: .trash).foregroundStyle(Theme.secondaryText).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Supprimer")
            .accessibilityLabel("Supprimer")
            .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3 }
        }
        .padding(.horizontal, RowDivider.inset).padding(.vertical, 14)
    }
}
