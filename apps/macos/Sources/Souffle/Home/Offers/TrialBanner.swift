import SwiftUI

/// En haut de l'Accueil : les jours d'essai restants.
struct TrialBanner: View {
    let title: String

    var body: some View {
        HStack(spacing: 10) {
            LineIconView(icon: .hourglass).foregroundStyle(Theme.lime700)
            Text(title).font(AppFont.font(13, .semibold)).foregroundStyle(Theme.lime950)
            Spacer(minLength: 12)
        }
        .padding(.horizontal, 16).padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.lime100))
    }
}
