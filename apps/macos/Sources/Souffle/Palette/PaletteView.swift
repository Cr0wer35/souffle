import SouffleStorage
import SwiftUI

/// La recherche partout, piste A de la planche : un grand champ, les résultats groupés, les touches en bas.
struct PaletteView: View {
    static let size = CGSize(width: 640, height: 452)

    @Bindable var model: PaletteModel
    @FocusState private var focused: Bool
    @Environment(\.rendersStillAnimations) private var rendersStill

    var body: some View {
        VStack(spacing: 0) {
            field
            Rectangle().fill(Theme.border.opacity(0.6)).frame(height: 1)
            content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            footer
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.border, lineWidth: 1))
        .onAppear { focused = true }
    }

    private var field: some View {
        HStack(spacing: 12) {
            AnimationView(animation: .mascotIdle).frame(width: 22, height: 30)
            if rendersStill {
                // ImageRenderer ne dessine pas un champ AppKit : le texte seul, comme à l'écran.
                Text(model.query.isEmpty ? "Rechercher dans Souffle" : model.query)
                    .font(AppFont.font(18)).foregroundStyle(model.query.isEmpty ? Theme.muted : Theme.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                TextField("Rechercher dans Souffle", text: $model.query)
                    .textFieldStyle(.plain)
                    .font(AppFont.font(18))
                    .focused($focused)
            }
        }
        .padding(.horizontal, 18).frame(height: 60)
    }

    @ViewBuilder
    private var content: some View {
        if model.sections.isEmpty && !model.searching {
            nothingFound
        } else {
            ScrollViewReader { proxy in
                ScrollIfLive {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(model.sections) { section in sectionView(section) }
                    }
                    .padding(8)
                }
                .onChange(of: model.selection) { _, _ in
                    if let id = model.selectedItem?.id { proxy.scrollTo(id) }
                }
            }
        }
    }

    private func sectionView(_ section: PaletteSection) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(section.title.uppercased())
                .font(AppFont.font(10.5, .bold)).tracking(0.8).foregroundStyle(Theme.muted)
                .padding(.horizontal, 10).padding(.top, 6).padding(.bottom, 4)
            ForEach(section.items) { item in
                PaletteRow(item: item, selected: model.selectedItem == item)
                    .id(item.id)
                    .onHover { if $0 { model.select(item) } }
                    .onTapGesture { model.open(item) }
            }
        }
    }

    private var nothingFound: some View {
        VStack(spacing: 10) {
            AnimationView(animation: .mascotSleepy).frame(width: 36, height: 50)
            Text("Rien pour « \(model.query) »").font(AppFont.display(18)).foregroundStyle(Theme.ink)
                .lineLimit(1)
            Text("Essayez un seul mot, ou le début d’un mot : « fact » trouve « facture ».")
                .font(AppFont.font(13)).foregroundStyle(Theme.secondaryText)
                .multilineTextAlignment(.center).frame(maxWidth: 320)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var footer: some View {
        // Seulement les touches qui font quelque chose maintenant.
        HStack(spacing: 16) {
            if let item = model.selectedItem {
                if model.items.count > 1 { hint(["↑", "↓"], "choisir") }
                if case .recent = item.target { hint(["↩"], "reprendre") } else { hint(["↩"], "ouvrir") }
                if item.copyText != nil { hint(["⌘", "↩"], "copier") }
            }
            Spacer()
            hint(["esc"], "fermer")
        }
        .padding(.horizontal, 16).frame(height: 40)
        .background(Theme.surface.opacity(0.6))
        .overlay(alignment: .top) { Rectangle().fill(Theme.border.opacity(0.6)).frame(height: 1) }
    }

    private func hint(_ keys: [String], _ label: String) -> some View {
        HStack(spacing: 4) {
            ForEach(keys, id: \.self) { Keycap(label: $0) }
            Text(label).font(AppFont.font(12)).foregroundStyle(Theme.secondaryText).padding(.leading, 2)
        }
    }
}

/// Une ligne : son icône, le texte avec les mots trouvés en citron, l'app et l'heure.
private struct PaletteRow: View {
    let item: PaletteItem
    let selected: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: item.symbol)
                .font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.lime600)
                .frame(width: 26, height: 26)
                .background(RoundedRectangle(cornerRadius: 7).fill(Theme.surface))
            Text(highlighted).font(AppFont.font(14)).foregroundStyle(Theme.ink)
                .lineLimit(1).truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            if !item.meta.isEmpty {
                Text(item.meta).font(AppFont.font(12)).foregroundStyle(Theme.muted).lineLimit(1)
            }
        }
        .padding(.horizontal, 10).frame(height: 40)
        .background(RoundedRectangle(cornerRadius: 10).fill(selected ? Theme.lime50 : Color.clear))
        .overlay(alignment: .leading) {
            if selected { RoundedRectangle(cornerRadius: 2).fill(Theme.lime600).frame(width: 3, height: 22) }
        }
        .contentShape(Rectangle())
    }

    private var highlighted: AttributedString {
        item.parts.reduce(into: AttributedString()) { text, part in
            var run = AttributedString(part.text)
            if part.isHighlighted {
                run.backgroundColor = Theme.lime200
                run.foregroundColor = Theme.lime950
                run.font = AppFont.font(14, .semibold)
            }
            text += run
        }
    }
}
