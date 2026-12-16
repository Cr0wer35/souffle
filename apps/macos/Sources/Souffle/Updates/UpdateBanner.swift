import SouffleCore
import SwiftUI

/// En haut de l'Accueil, quand une version plus récente est sortie : une ligne et un bouton, jamais une fenêtre.
struct UpdateBanner: View {
    let version: AppVersion
    let open: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            LineIconView(icon: .arrowDown).foregroundStyle(Theme.lime700)
            Text("Souffle \(version.description) est là").font(AppFont.font(13, .semibold)).foregroundStyle(Theme.lime950)
            Spacer(minLength: 12)
            Button("Mettre à jour", action: open).buttonStyle(SecondaryButtonStyle(size: .row))
        }
        .padding(.leading, 16).padding(.trailing, 8).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.lime100))
    }
}
