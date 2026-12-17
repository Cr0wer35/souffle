import SwiftUI

/// Le dessin d'un menu de Souffle : une carte blanche, des lignes avec leur icône, des choix dessinés.
struct MenuPanelView: View {
    let model: MenuModel
    var width: CGFloat = 250

    private static let corner: CGFloat = 16

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(model.groups.enumerated()), id: \.offset) { index, lines in
                if index > 0 {
                    Rectangle().fill(Theme.border).frame(height: 1).padding(.horizontal, 10).padding(.vertical, 6)
                }
                ForEach(Array(lines.enumerated()), id: \.offset) { offset, line in
                    draw(line, at: model.firstLine(ofGroup: index) + offset)
                }
            }
        }
        .padding(7)
        .frame(width: width)
        .fixedSize(horizontal: false, vertical: true)
        .background(RoundedRectangle(cornerRadius: Self.corner).fill(.white))
        .overlay(RoundedRectangle(cornerRadius: Self.corner).strokeBorder(Theme.border))
    }

    @ViewBuilder
    private func draw(_ line: MenuLine, at index: Int) -> some View {
        switch line {
        case .row(let choice): row(choice, at: .init(line: index, column: 0))
        case .tiles(let title, let choices): tiles(title, choices, line: index)
        }
    }

    private func row(_ choice: MenuChoice, at position: MenuModel.Position) -> some View {
        let color = choice.isDestructive ? StatusColors.red : Theme.ink
        return button(choice, at: position) {
            HStack(spacing: 11) {
                if let icon = choice.icon { LineIconView(icon: icon, size: 17) }
                Text(choice.title).font(AppFont.font(13.5, .medium)).lineLimit(1)
                Spacer(minLength: 8)
                if choice.opens { LineIconView(icon: .forward, size: 14, weight: 2.2).foregroundStyle(Theme.muted) }
                if choice.isSelected { LineIconView(icon: .check, size: 15, weight: 2.6).foregroundStyle(Theme.lime700) }
            }
            .foregroundStyle(color)
            .padding(.horizontal, 10)
            .frame(height: 36)
            .background(RoundedRectangle(cornerRadius: 10).fill(model.pointed == position ? Theme.surface : .clear))
        }
    }

    private func tiles(_ title: String, _ choices: [MenuChoice], line: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(AppFont.font(12, .semibold)).foregroundStyle(Theme.secondaryText).padding(.leading, 4)
            HStack(spacing: 4) {
                ForEach(Array(choices.enumerated()), id: \.element.id) { column, choice in
                    let position = MenuModel.Position(line: line, column: column)
                    button(choice, at: position) {
                        PictureChoice(title: choice.title, isSelected: choice.isSelected, isPointed: model.pointed == position, textSize: 11) {
                            choice.picture
                        }
                    }
                }
            }
        }
        .padding(.init(top: 8, leading: 6, bottom: 8, trailing: 6))
    }

    private func button(_ choice: MenuChoice, at position: MenuModel.Position, @ViewBuilder label: () -> some View) -> some View {
        Button { model.run(choice) } label: { label().contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .disabled(!choice.isEnabled)
            .opacity(choice.isEnabled ? 1 : 0.4)
            .onHover { model.point($0 ? position : nil) }
            .accessibilityLabel(choice.title)
            .accessibilityAddTraits(choice.isSelected ? .isSelected : [])
    }
}

/// Un choix qui se voit : son dessin dans un cadre, son nom dessous.
struct PictureChoice<Picture: View>: View {
    let title: String
    let isSelected: Bool
    var isPointed = false
    var textSize: CGFloat = 12.5
    @ViewBuilder let picture: Picture

    var body: some View {
        VStack(spacing: 7) {
            picture.frame(maxWidth: .infinity)
            Text(title).font(AppFont.font(textSize, .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
        }
        .padding(.init(top: 6, leading: 6, bottom: 8, trailing: 6))
        .frame(minWidth: 0, maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 14).fill(.white))
        .overlay(RoundedRectangle(cornerRadius: 14)
            .strokeBorder(isSelected ? Theme.lime500 : isPointed ? Theme.border : .clear, lineWidth: isSelected ? 2 : 1.5))
    }
}
