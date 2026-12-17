import SouffleCore
import SwiftUI

/// Réglages › Compte, au-dessus de l'adresse : voir les offres, ou gérer ce que l'on a et le quitter.
struct PlanSection: View {
    let model: HomeModel

    private var billing: BillingModel { model.billing }
    private var leaving: LeavingModel { model.leaving }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let refund = billing.billing?.refund {
                RowGroup {
                    SettingRow(title: refund.isPending ? "Rétractation en cours" : "Rétractation faite", detail: refund.said()) { EmptyView() }
                }
            }
            plan
            // Seulement pendant les 14 jours d'un achat : la loi veut ces mots et un accès facile, pas une ligne entière.
            if billing.billing?.withdrawUntil != nil { WithdrawLink { leaving.open(.withdraw) } }
        }
    }

    @ViewBuilder private var plan: some View {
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
                       detail: billing.billing?.subscription?.detail(now: Date()) ?? "Votre carte et vos factures.") {
                Button(manageTitle, action: billing.manage)
                    .buttonStyle(SecondaryButtonStyle(size: .row)).disabled(billing.isOpening)
            }
            if let subscription = billing.billing?.subscription { departure(subscription) }
            if billing.billing?.offers.contains(.lifetime) == true {
                RowDivider()
                SettingRow(title: "Offre à vie, \(Offer.lifetime.price)",
                           detail: "Une seule fois, pour toujours. Votre abonnement ne se renouvelle plus et va jusqu’au bout de ce que vous avez payé.") {
                    Button("Prendre l’offre") { billing.pay(.lifetime) }
                        .buttonStyle(SecondaryButtonStyle(size: .row)).disabled(billing.isOpening)
                }
            }
            note
        }
        // Une phrase d'une visite d'avant ne dit plus rien de vrai.
        .onAppear {
            if billing.note != .checking { billing.clearNote() }
            leaving.forgetError()
        }
    }

    @ViewBuilder private func departure(_ subscription: Billing.Subscription) -> some View {
        if subscription.isEnding {
            RowDivider()
            SettingRow(title: "Reprendre mon abonnement", detail: "Il se renouvelle comme avant, sans rien payer aujourd’hui.") {
                Button(leaving.isWorking ? "Un instant…" : "Reprendre", action: leaving.resume)
                    .buttonStyle(SecondaryButtonStyle(size: .row)).disabled(leaving.isWorking)
            }
            if leaving.sheet == nil, let error = leaving.error { SettingWarning(message: error) }
        } else if subscription.canStop {
            RowDivider()
            SettingRow(title: "Résilier votre contrat", detail: subscription.stopDetail()) {
                Button("Résilier…") { leaving.open(.stop) }.buttonStyle(SecondaryButtonStyle(size: .row))
            }
        }
    }

    private var manageTitle: String {
        if billing.isOpening { return "Ouverture…" }
        return billing.billing?.isCardRefused == true ? "Changer de carte" : "Carte et factures"
    }

    @ViewBuilder private var note: some View {
        if let note = billing.note { SettingWarning(message: note.text) }
    }
}

private struct WithdrawLink: View {
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            (Text("Acheté il y a moins de 14\u{00A0}jours\u{00A0}? ") + Text("Renoncer au contrat ici").underline())
                .font(AppFont.font(12)).foregroundStyle(Theme.secondaryText)
                .padding(.vertical, 4).contentShape(Rectangle())
        }
        .buttonStyle(.plain).padding(.leading, RowDivider.inset)
    }
}
