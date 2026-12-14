import SouffleCore
import SwiftUI

/// Réglages › Réunions : la taille de la languette, choisie sur trois petits écrans.
struct TabSizeChoice: View {
    let selection: RecordingTabSize
    let select: (RecordingTabSize) -> Void

    var body: some View {
        HStack(spacing: 12) {
            ForEach(RecordingTabSize.allCases, id: \.self) { size in
                let selected = size == selection
                Button { select(size) } label: {
                    VStack(spacing: 7) {
                        MiniScreen(size: size)
                            .overlay(RoundedRectangle(cornerRadius: 10)
                                .strokeBorder(selected ? Theme.lime600 : Theme.border, lineWidth: selected ? 2 : 1))
                        Text(Self.label(size)).font(AppFont.font(12.5, selected ? .semibold : .medium))
                            .foregroundStyle(selected ? Theme.ink : Theme.secondaryText)
                            .lineLimit(1)
                    }
                    .fixedSize()
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Self.label(size))
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .animation(.easeOut(duration: 0.15), value: selection)
    }

    static func label(_ size: RecordingTabSize) -> String {
        switch size {
        case .small: "Petite"
        case .large: "Grande"
        case .hidden: "Masquée"
        }
    }
}

/// Un écran en miniature : la barre des menus, et la languette à sa taille.
private struct MiniScreen: View {
    let size: RecordingTabSize
    private static let red = Color(hex: 0xFF3B30)

    var body: some View {
        ZStack(alignment: .trailing) {
            Color(hex: 0xDCE3EA)
            VStack(spacing: 0) {
                HStack {
                    Spacer()
                    if size == .hidden { Circle().fill(Self.red).frame(width: 4, height: 4).padding(.trailing, 13) }
                }
                .frame(height: 9)
                .background(Theme.surface)
                Spacer()
            }
            switch size {
            case .small:
                ScreenEdge.right.shape(radius: 4.5).fill(Theme.ink).frame(width: 22, height: 9)
                    .overlay(alignment: .leading) { Circle().fill(Self.red).frame(width: 3, height: 3).padding(.leading, 4) }
            case .large:
                ScreenEdge.right.shape(radius: 6).fill(Theme.ink).frame(width: 32, height: 34)
                    .overlay {
                        VStack(spacing: 4) {
                            Capsule().fill(Theme.lime400).frame(width: 7, height: 14)
                            Circle().fill(Self.red).frame(width: 3, height: 3)
                        }
                    }
            case .hidden:
                EmptyView()
            }
        }
        .frame(width: 106, height: 70)
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}
