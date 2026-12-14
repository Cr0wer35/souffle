import SouffleCore
import SwiftUI

/// Par-dessus la fenêtre : l'essai est fini, la semaine gratuite est utilisée, ou la personne veut voir les offres. Avec
/// une carte refusée, rien n'est à choisir : l'abonnement attend une carte qui marche.
struct OffersSheet: View {
    /// En dessous, le temps gagné n'a rien d'impressionnant : il n'est pas dit.
    private static let minutesWorthSaying = 10

    let reason: OffersModel.Reason
    @Bindable var model: OffersModel
    let billing: BillingModel
    /// nil pendant l'essai.
    let week: FreeWeek?
    let insights: DictationInsights

    private var isCardRefused: Bool { billing.billing?.isCardRefused == true }
    private var offers: [Offer] { isCardRefused ? [] : billing.billing?.offers ?? [] }

    var body: some View {
        OverlaySheet(width: offers.isEmpty ? 480 : 660, label: title, close: model.close) {
            AnimationView(animation: offers.isEmpty && reason == .weekUsedUp ? .mascotSleepy : .mascotIdle)
                .frame(width: 96, height: 96)
            Text(title).headline(31).padding(.top, 10)
            Text(explanation)
                .font(AppFont.font(15)).foregroundStyle(Theme.secondaryText)
                .multilineTextAlignment(.center).lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
            if isCardRefused {
                // Un échec se lit dans la barre latérale, sous la même phrase.
                Button {
                    model.close()
                    billing.manage()
                } label: {
                    Text("Changer de carte").frame(maxWidth: .infinity)
                }
                .buttonStyle(PrimaryButtonStyle(height: 50)).padding(.top, 22)
                laterLink
            } else if offers.isEmpty {
                Button(later, action: model.close)
                    .buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction)
                    .padding(.top, 22)
            } else {
                choices.padding(.top, 30)
                // Pas de touche Entrée : la feuille s'ouvre parfois toute seule, pendant que l'on tape.
                Button { billing.pay(model.chosen) } label: {
                    Text(billing.isOpening ? "Ouverture…" : "Continuer avec Souffle").frame(maxWidth: .infinity)
                }
                .buttonStyle(PrimaryButtonStyle(height: 50)).disabled(billing.isOpening || billing.note == .checking)
                .padding(.top, 18)
                if let note = billing.note { noteLine(note).padding(.top, 12) }
                laterLink
            }
        }
    }

    private var laterLink: some View {
        Button(action: model.close) {
            Text(later).font(AppFont.font(13, .semibold)).foregroundStyle(Theme.secondaryText)
                .padding(8).contentShape(Rectangle())
        }
        .buttonStyle(.plain).padding(.top, 8)
    }

    private var choices: some View {
        HStack(spacing: 10) {
            ForEach(offers, id: \.self) { offer in
                OfferCard(offer: offer, badge: offer == .lifetime ? billing.billing?.placesLeft : nil,
                          isChosen: model.chosen == offer) { model.chosen = offer }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .animation(.easeOut(duration: 0.15), value: model.chosen)
    }

    private func noteLine(_ note: BillingModel.Note) -> some View {
        Text(note.text)
            .font(AppFont.font(13, .medium)).foregroundStyle(Theme.ink)
            .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
    }

    private var saysTimeSaved: Bool { insights.minutesSaved >= Self.minutesWorthSaying }

    private var title: String {
        if isCardRefused { return "Votre carte a été refusée" }
        return switch reason {
        case .trialEnded where saysTimeSaved: "Vous avez gagné \(ProgressPane.duration(insights.minutesSaved))."
        case .trialEnded: "Votre essai est fini."
        case .weekUsedUp where week?.isUsedUp == true: "\(FreeWeek.words.formatted()) mots, déjà\u{00A0}!"
        case .weekUsedUp: "Semaine gratuite utilisée"
        case .asked: "Parlez sans compter."
        }
    }

    private var explanation: String {
        if isCardRefused { return "Changez-la pour parler à nouveau sans compter." }
        switch reason {
        case .trialEnded where saysTimeSaved:
            return "\(insights.totalWords.formatted()) mots dictés au lieu d’être tapés.\nVotre essai est fini. On continue\u{00A0}?"
        case .trialEnded:
            return "On continue\u{00A0}?"
        case .weekUsedUp:
            let used = "Votre semaine gratuite est utilisée. \(week?.end(now: Date())?.restart ?? "")"
            return offers.isEmpty ? used : "\(used)\nOu tout de suite, sans compter\u{00A0}:"
        case .asked:
            return "Vos dictées et vos réunions, toute la semaine."
        }
    }

    private var later: String {
        if isCardRefused { return "Plus tard" }
        return switch reason {
        case .weekUsedUp: week?.end(now: Date()).map { "Attendre \($0.name)" } ?? "Plus tard"
        case .asked where week == nil: "Plus tard"
        case .trialEnded, .asked: "Rester en gratuit, \(FreeWeek.words.formatted()) mots par semaine"
        }
    }
}

private struct OfferCard: View {
    let offer: Offer
    let badge: String?
    let isChosen: Bool
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            VStack(alignment: .leading, spacing: 0) {
                Text(offer.name).font(AppFont.font(14, .semibold))
                Text(offer.price).headline(31).padding(.top, 10)
                Text(offer.detail).font(AppFont.font(13)).lineSpacing(2)
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
                Spacer(minLength: 0)
            }
            .foregroundStyle(isChosen ? Theme.lime950 : Theme.ink)
            .padding(18)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 20).fill(isChosen ? Theme.lime200 : Theme.surface))
            .contentShape(RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) {
            if let badge {
                Text(badge)
                    .font(AppFont.font(12, .semibold)).foregroundStyle(Theme.lime400)
                    .padding(.horizontal, 10).frame(height: 23)
                    .background(Capsule().fill(Theme.lime950))
                    .offset(x: -12, y: -11)
                    .allowsHitTesting(false)
            }
        }
        .accessibilityLabel([offer.name, offer.price, offer.detail, badge].compactMap(\.self).joined(separator: ", "))
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}
