import SwiftUI

/// Une touche de clavier dessinée : « fn », « ⌥ »… Enfoncée, elle descend et passe en citron.
struct Keycap: View {
    enum Size {
        case small, large

        var font: CGFloat { self == .small ? 11 : 18 }
        var frame: CGSize { self == .small ? CGSize(width: 30, height: 22) : CGSize(width: 64, height: 56) }
        var radius: CGFloat { self == .small ? 6 : 12 }
        var depth: CGFloat { self == .small ? 2 : 4 }
    }

    let label: String
    var size: Size = .small
    var pressed = false

    var body: some View {
        Text(label)
            .font(AppFont.font(size.font, .semibold))
            .foregroundStyle(Theme.ink)
            .frame(minWidth: size.frame.width, minHeight: size.frame.height)
            .padding(.horizontal, size == .small ? 4 : 0)
            .background(RoundedRectangle(cornerRadius: size.radius).fill(pressed ? Theme.lime200 : Color.white))
            .overlay(RoundedRectangle(cornerRadius: size.radius).stroke(Theme.border))
            .shadow(color: .black.opacity(pressed ? 0.02 : 0.12), radius: pressed ? 1 : 0, y: pressed ? 1 : size.depth)
            .offset(y: pressed ? size.depth - 1 : 0)
    }
}
