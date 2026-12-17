import SouffleCore
import SwiftUI

/// Le serveur a confirmé le paiement.
struct ThanksSheet: View {
    let offer: Offer
    let close: () -> Void

    var body: some View {
        OverlaySheet(width: 480, label: "Merci\u{00A0}!", close: close) {
            AnimationView(animation: .mascotHappy).frame(width: 110, height: 110)
            Text("Merci\u{00A0}!").headline(31).padding(.top, 10)
            Text(offer == .lifetime ? "Souffle est à vous, pour toujours." : "Parlez sans compter, c’est parti.")
                .font(AppFont.font(15)).foregroundStyle(Theme.secondaryText)
                .padding(.top, 8)
            Button("Continuer", action: close)
                .buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction)
                .padding(.top, 22)
        }
    }
}
