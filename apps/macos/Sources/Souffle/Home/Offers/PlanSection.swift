import SouffleCore
import SwiftUI

/// Réglages › Compte, au-dessus de l'adresse : voir les offres, ou gérer ce que l'on a.
struct PlanSection: View {
    let model: HomeModel

    private var billing: BillingModel { model.billing }

    var body: some View {
        switch model.accountPlan {
        case .trial, .free:
            if billing.billing?.isCardRefused == true {
                subscription
            } else if billing.isOpen {
                RowGroup {
                    SettingRow(title: "Parler sans compter", detail: "Par mois, par an, ou une fois pour toutes.") {
                        Button("Voir les offres") { model.offers.open(.asked) }.buttonStyle(SecondaryButtonStyle(size: .row))
                    }
                }
            }
        case .subscriber:
            subscription
        case .lifetime:
            RowGroup {
                SettingRow(title: "Souffle à vie", detail: "Payé une seule fois, pour toujours.") { EmptyView() }
            }
        case .other:
            EmptyView()
        }
    }

    private var subscription: some View {
        RowGroup {
            SettingRow(title: billing.billing?.subscription?.title ?? "Abonnement",
                       detail: billing.billing?.subscription?.detail(now: Date()) ?? "Carte, factures et arrêt, en deux clics.") {
                Button(manageTitle, action: billing.manage)
                    .buttonStyle(SecondaryButtonStyle(size: .row)).disabled(billing.isOpening)
            }
            if billing.billing?.offers.contains(.lifetime) == true {
                RowDivider()
                SettingRow(title: "Offre à vie, \(Offer.lifetime.price)",
                           detail: "Une seule fois, pour toujours. Votre abonnement s’arrête aussitôt, sans remboursement des jours restants.") {
                    Button("Prendre l’offre") { billing.pay(.lifetime) }
                        .buttonStyle(SecondaryButtonStyle(size: .row)).disabled(billing.isOpening)
                }
            }
            note
        }
        // Une phrase d'une visite d'avant ne dit plus rien de vrai.
        .onAppear { if billing.note != .checking { billing.clearNote() } }
    }

    private var manageTitle: String {
        if billing.isOpening { return "Ouverture…" }
        return billing.billing?.isCardRefused == true ? "Changer de carte" : "Gérer mon abonnement"
    }

    @ViewBuilder private var note: some View {
        if let note = billing.note { SettingWarning(message: note.text) }
    }
}
