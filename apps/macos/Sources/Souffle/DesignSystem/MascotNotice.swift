import SwiftUI

/// Ce que Souffle a à dire à la place d'un contenu : il travaille, il attend ou il n'a pas pu. La mascotte, une phrase,
/// et un bouton s'il y a quelque chose à faire.
struct MascotNotice<Action: View>: View {
    let animation: SouffleAnimation
    let title: String
    var detail: String?
    @ViewBuilder let action: Action

    var body: some View {
        HStack(spacing: 14) {
            AnimationView(animation: animation, playback: .loop).frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(AppFont.font(15, .semibold)).foregroundStyle(Theme.ink)
                if let detail { Text(detail).font(AppFont.font(13)).foregroundStyle(Theme.secondaryText) }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            action
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: CardCorner.standard).fill(Theme.lime50))
    }
}
