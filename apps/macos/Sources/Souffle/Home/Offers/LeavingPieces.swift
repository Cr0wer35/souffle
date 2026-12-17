import SouffleCore
import SwiftUI

/// Ce qui change en partant, une ligne par chose.
struct LeavingChanges: View {
    let lines: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(lines, id: \.self) { line in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Circle().fill(Theme.muted).frame(width: 5, height: 5).offset(y: -3)
                    Text(line).font(AppFont.font(14)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.surface))
        .padding(.top, 16)
    }
}

/// Une proposition, à côté de la confirmation et jamais à sa place.
struct StayOffer: View {
    let isWorking: Bool
    let stay: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Vos deux prochains mois à \(HalfPrice.price)")
                    .font(AppFont.font(14, .semibold)).foregroundStyle(Theme.lime950)
                Text("Moitié prix, puis \(Offer.month.price) comme avant.")
                    .font(AppFont.font(13)).foregroundStyle(Theme.lime900)
            }
            Spacer(minLength: 0)
            Button("Rester à moitié prix", action: stay)
                .buttonStyle(PrimaryButtonStyle(height: 38)).fixedSize().disabled(isWorking)
        }
        .padding(.leading, 18).padding(.trailing, 14).padding(.vertical, 14)
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.lime100))
    }
}

/// « Pourquoi ? » : cinq réponses au choix, ou aucune.
struct LeavingReasons: View {
    let model: LeavingModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Pourquoi\u{00A0}? (facultatif)").font(AppFont.font(13)).foregroundStyle(Theme.secondaryText)
            FlowLayout(spacing: 6) {
                ForEach(LeavingReason.allCases, id: \.self) { reason in
                    ChoiceChip(title: reason.label, selected: model.reason == reason) { model.choose(reason) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 16)
    }
}

/// Garder et confirmer, aussi lisibles l'un que l'autre. Pas de touche Entrée : partir ne se fait pas sans le vouloir.
struct LeavingButtons: View {
    let keep: String
    let confirm: String
    let model: LeavingModel
    let action: () -> Void

    var body: some View {
        if let error = model.error { LeavingError(message: error) }
        HStack(spacing: 10) {
            Button(keep, action: model.close)
            Spacer(minLength: 0)
            Button(model.isWorking ? "Un instant…" : confirm, action: action).disabled(model.isWorking)
        }
        .buttonStyle(SecondaryButtonStyle())
        .padding(.top, 20)
    }
}

/// Rien n'est fait, ou pas en entier : on peut redemander.
struct LeavingError: View {
    let message: String

    var body: some View {
        Text(message)
            .font(AppFont.font(13, .medium)).foregroundStyle(StatusColors.amberText)
            .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            .padding(.top, 14)
    }
}
