import SouffleCore
import SwiftUI

/// « À découvrir » : quatre choses que Souffle sait faire. Chacune ouvre la chose même, et se coche une fois essayée.
struct DiscoveriesCard: View {
    let discoveries: Discoveries
    let open: (Discoveries.Item) -> Void
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Text("À découvrir").font(AppFont.font(15, .semibold)).foregroundStyle(Theme.lime950)
                Text("\(discoveries.done.count) sur \(Discoveries.Item.allCases.count)")
                    .font(AppFont.font(13)).foregroundStyle(Theme.lime950.opacity(0.75))
                Spacer()
                Button(action: dismiss) {
                    LineIconView(icon: .close, size: 16).foregroundStyle(Theme.lime950.opacity(0.75))
                        .frame(width: 28, height: 28).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Ne plus afficher")
                .accessibilityLabel("Ne plus afficher")
            }
            HStack(spacing: 10) {
                ForEach(Discoveries.Item.allCases, id: \.self) { item in
                    DiscoveryTile(item: item, isDone: discoveries.done.contains(item)) { open(item) }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .background(RoundedRectangle(cornerRadius: CardCorner.figure).fill(Theme.lime100))
    }
}

private struct DiscoveryTile: View {
    let item: Discoveries.Item
    let isDone: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    AnimationView(animation: item.icon, playback: .once).frame(width: 24, height: 24)
                    Spacer()
                    if isDone { CheckBadge() }
                }
                Text(item.title).font(AppFont.font(13, .semibold)).foregroundStyle(isDone ? Theme.secondaryText : Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: CardCorner.standard).fill(Color.white))
            .contentShape(RoundedRectangle(cornerRadius: CardCorner.standard))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.title)
        .accessibilityValue(isDone ? "Essayé" : "À essayer")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, action)
    }
}

private extension Discoveries.Item {
    var title: String {
        switch self {
        case .rewrite: "Réécrire à la voix"
        case .correct: "Corriger ce que je tape"
        case .meeting: "Une réunion"
        case .words: "Mes mots à moi"
        }
    }

    var icon: SouffleAnimation {
        switch self {
        case .rewrite: .iconDictation
        case .correct: .iconCorrection
        case .meeting: .iconMeetings
        case .words: .iconStyle
        }
    }
}
