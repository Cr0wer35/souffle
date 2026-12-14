import SouffleCore
import SwiftUI

/// Par-dessus la fenêtre : l'essai est fini, ou la semaine gratuite est utilisée.
struct OffersSheet: View {
    /// En dessous, le temps gagné n'a rien d'impressionnant : il n'est pas dit.
    private static let minutesWorthSaying = 10

    let reason: OffersModel.Reason
    let week: FreeWeek
    let insights: DictationInsights
    let close: () -> Void

    var body: some View {
        ZStack {
            Color.white.opacity(0.82)
            VStack(spacing: 0) {
                AnimationView(animation: reason == .trialEnded ? .mascotIdle : .mascotSleepy).frame(width: 110, height: 110)
                Text(title).headline(31).padding(.top, 10)
                Text(explanation)
                    .font(AppFont.font(15)).foregroundStyle(Theme.secondaryText)
                    .multilineTextAlignment(.center).lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
                Button(later, action: close)
                    .buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction)
                    .padding(.top, 22)
            }
            .padding(.horizontal, 34).padding(.top, 30).padding(.bottom, 24)
            .frame(width: 480)
            .background {
                // L'ombre sur le fond seul : posée sur le tout, elle déborde autour du texte.
                RoundedRectangle(cornerRadius: 28).fill(Color.white)
                    .shadow(color: Theme.lime950.opacity(0.16), radius: 30, y: 14)
            }
            .overlay(RoundedRectangle(cornerRadius: 28).stroke(Theme.border))
        }
        .onExitCommand(perform: close)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }

    private var saysTimeSaved: Bool { insights.minutesSaved >= Self.minutesWorthSaying }

    private var title: String {
        switch reason {
        case .trialEnded where saysTimeSaved: "Vous avez gagné \(ProgressPane.duration(insights.minutesSaved))."
        case .trialEnded: "Votre essai est fini."
        case .weekUsedUp where week.isUsedUp: "\(FreeWeek.words.formatted()) mots, déjà\u{00A0}!"
        case .weekUsedUp: "Semaine gratuite utilisée"
        }
    }

    private var explanation: String {
        switch reason {
        case .trialEnded where saysTimeSaved:
            "\(insights.totalWords.formatted()) mots dictés au lieu d’être tapés.\nVotre essai est fini. On continue\u{00A0}?"
        case .trialEnded:
            "On continue\u{00A0}?"
        case .weekUsedUp:
            "Votre semaine gratuite est utilisée. \(week.end(now: Date())?.restart ?? "")"
        }
    }

    private var later: String {
        switch reason {
        case .trialEnded: "Rester en gratuit, \(FreeWeek.words.formatted()) mots par semaine"
        case .weekUsedUp: week.end(now: Date()).map { "Attendre \($0.name)" } ?? "Plus tard"
        }
    }
}
