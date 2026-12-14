import SouffleCore
import SwiftUI

/// En bas de la barre latérale, les jours laissés après une carte refusée. Discret : Souffle marche encore.
struct CardRefusedCard: View {
    let billing: BillingModel

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Votre carte a été refusée").font(AppFont.font(13, .semibold)).foregroundStyle(Theme.ink)
            Button(action: billing.manage) {
                Text(billing.isOpening ? "Ouverture…" : "Changer de carte")
                    .font(AppFont.font(13, .semibold)).foregroundStyle(Theme.lime700)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain).disabled(billing.isOpening)
            if case .failed(let message) = billing.note {
                Text(message).font(AppFont.font(12)).foregroundStyle(Theme.secondaryText).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18).fill(Color.white))
    }
}
