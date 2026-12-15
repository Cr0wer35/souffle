import SouffleCore
import SwiftUI

/// Par-dessus la fenêtre : résilier à la fin de ce qui est payé, ou renoncer dans les 14 jours. Ce qui change, la raison
/// (facultative) et la confirmation tiennent sur une seule feuille : deux clics en tout, jamais une étape de plus.
struct LeavingSheet: View {
    let sheet: LeavingModel.Sheet
    let model: LeavingModel
    let billing: Billing?
    /// La fin de l'essai, s'il court encore : payer pendant l'essai ne l'use pas.
    let trialEnd: Date?

    var body: some View {
        switch sheet {
        case .stop: stop
        case .withdraw: withdraw
        case .stopped: stopped
        case .stayed:
            done(.mascotHappy, title: "Merci de rester\u{00A0}!",
                 text: "Vos deux prochains mois passent à \(HalfPrice.price), puis \(Offer.month.price) comme avant.")
        case .withdrawn(let cents):
            done(.mascotSleepy, title: "C’est fait",
                 text: "\(Euros.text(cents: cents)) reviennent sur votre carte, sous 5 à 10\u{00A0}jours ouvrés. Un e-mail le confirme.")
        }
    }

    // MARK: - Résilier

    private var isCardRefused: Bool { billing?.isCardRefused == true }

    private var stop: some View {
        OverlaySheet(width: 540, label: "Résilier votre contrat", close: model.close) {
            heading("Résilier votre contrat", stopExplanation)
            LeavingChanges(lines: [
                "\(FreeWeek.words.formatted(.number.locale(Locale(identifier: "fr_FR")))) mots par semaine, au lieu de sans compter",
                "\(FreeWeek.meetingMinutes)\u{00A0}minutes de réunion par semaine",
                "Vos dictées et votre Plume restent sur ce Mac",
            ])
            if billing?.canTakeOffer == true { StayOffer(isWorking: model.isWorking, stay: model.stay).padding(.top, 12) }
            LeavingReasons(model: model)
            LeavingButtons(keep: "Garder mon abonnement", confirm: "Confirmer la résiliation", model: model, action: model.stop)
        }
    }

    private var stopExplanation: String {
        if isCardRefused {
            return "Votre dernier paiement n’est pas passé\u{00A0}: l’abonnement s’arrête aussitôt, et vous ne devez rien. Ensuite\u{00A0}:"
        }
        guard let end = billing?.subscription?.endsAt else { return "Ensuite\u{00A0}:" }
        return "Souffle reste à vous jusqu’au \(FrenchDay.text(end)). Ensuite\u{00A0}:"
    }

    private var stopped: some View {
        OverlaySheet(width: 480, label: "C’est résilié", close: model.close) {
            if let subscription = billing?.subscription {
                heading("C’est résilié",
                        "Vous parlez sans compter jusqu’au \(FrenchDay.text(subscription.endsAt)), puis Souffle passe en formule gratuite. Un e-mail le confirme.")
                errorLine
                closeButton
                Button(action: model.resume) { quiet(model.isWorking ? "Un instant…" : "Reprendre mon abonnement") }
                    .buttonStyle(.plain).disabled(model.isWorking).padding(.top, 8)
            } else {
                heading("C’est résilié", "Votre abonnement est arrêté, et vous ne devez rien. Un e-mail le confirme.")
                closeButton
            }
        }
    }

    // MARK: - Renoncer

    private var withdraw: some View {
        OverlaySheet(width: 540, label: "Renoncer au contrat", close: model.close) {
            heading("Renoncer au contrat", withdrawExplanation)
            LeavingChanges(lines: [
                billing?.refundCents.map { "\(Euros.text(cents: $0)) remboursés sur votre carte, sous 5 à 10\u{00A0}jours ouvrés" },
                trialEnd.map { "Vous retrouvez votre essai, jusqu’au \(FrenchDay.text($0))" } ?? "Souffle passe en formule gratuite aujourd’hui",
                "Un e-mail confirme votre demande",
            ].compactMap(\.self))
            LeavingReasons(model: model)
            LeavingButtons(keep: "Garder Souffle", confirm: "Confirmer la rétractation", model: model, action: model.withdraw)
        }
    }

    private var withdrawExplanation: String {
        let last = billing?.withdrawUntil.map { " Vous avez jusqu’au \(FrenchDay.text($0)) inclus." } ?? ""
        return "Vous changez d’avis dans les 14\u{00A0}jours\u{00A0}: c’est votre droit, sans raison à donner.\(last)"
    }

    // MARK: - Morceaux

    private func done(_ mascot: SouffleAnimation, title: String, text: String) -> some View {
        OverlaySheet(width: 480, label: title, close: model.close) {
            heading(title, text, mascot: mascot)
            closeButton
        }
    }

    private var closeButton: some View {
        Button("Fermer", action: model.close)
            .buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction).padding(.top, 22)
    }

    @ViewBuilder private var errorLine: some View {
        if let error = model.error { LeavingError(message: error) }
    }

    @ViewBuilder private func heading(_ title: String, _ text: String, mascot: SouffleAnimation = .mascotSleepy) -> some View {
        AnimationView(animation: mascot).frame(width: 80, height: 80)
        Text(title).headline(28).padding(.top, 6)
        Text(text)
            .font(AppFont.font(15)).foregroundStyle(Theme.secondaryText)
            .multilineTextAlignment(.center).lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 8)
    }

    private func quiet(_ title: String) -> some View {
        Text(title).font(AppFont.font(13, .semibold)).foregroundStyle(Theme.secondaryText)
            .padding(8).contentShape(Rectangle())
    }
}
