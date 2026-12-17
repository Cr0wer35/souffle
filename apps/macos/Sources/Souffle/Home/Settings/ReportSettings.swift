import SouffleCore
import SwiftUI

/// Réglages › Réunions › Compte rendu : le style des prochaines réunions, les consignes d'« À ma façon », et un exemple
/// qui change avec eux.
struct ReportSettings: View {
    private static let exampleHeight: CGFloat = 460

    @Bindable var choice: ReportChoice

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 18) {
                styles
                if choice.style == .custom { words }
                Text("Vaut pour les prochaines réunions. Une réunion passée change de style depuis son menu.")
                    .font(AppFont.font(12.5)).foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(width: 332)
            example
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: CardCorner.standard).fill(.white))
        .surfaceCard()
        .animation(.easeOut(duration: 0.15), value: choice.style)
    }

    private var styles: some View {
        HStack(spacing: 4) {
            ForEach(ReportStyle.allCases, id: \.self) { style in
                let selected = style == choice.style
                Button { choice.style = style } label: {
                    PictureChoice(title: style.title, isSelected: selected, textSize: 11) { ReportStylePicture(style: style) }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(style.title)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Dites-le avec vos mots").font(AppFont.font(13, .semibold))
            NotesEditor(text: $choice.instructions, placeholder: "Ce qui compte pour vous, l’ordre, la longueur, le ton…", size: 13.5)
                .padding(.horizontal, 14).padding(.vertical, 12)
                .frame(height: 112)
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.border))
            FlowLayout {
                ForEach(ReportExample.ideas.filter { !choice.instructions.contains($0.sentence) }, id: \.label) { idea in
                    IdeaChip(text: idea.label) { add(idea) }
                }
            }
        }
    }

    private func add(_ idea: ReportExample.Idea) {
        let words = choice.instructions.trimmingCharacters(in: .whitespacesAndNewlines)
        choice.instructions = words.isEmpty ? idea.sentence : "\(words) \(idea.sentence)"
    }

    private var example: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Exemple").font(AppFont.font(12, .semibold)).foregroundStyle(Theme.secondaryText)
            ReportView(notes: ReportExample.notes(choice.recipe))
                .allowsHitTesting(false)
        }
        .padding(18)
        .fixedSize(horizontal: false, vertical: true)
        // Le haut d'un compte rendu suffit à le reconnaître : la suite s'efface.
        .frame(maxWidth: .infinity, alignment: .topLeading).frame(height: Self.exampleHeight, alignment: .top)
        .overlay(alignment: .bottom) {
            LinearGradient(colors: [Theme.surface.opacity(0), Theme.surface], startPoint: .top, endPoint: .bottom).frame(height: 56)
        }
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .combine)
    }
}
