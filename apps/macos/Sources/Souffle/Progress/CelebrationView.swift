import SouffleCore
import SwiftUI

/// Carte de fête par-dessus la fenêtre principale : confettis, mascotte qui saute, ce qui a été gagné.
/// Jamais pendant une dictée : seulement quand la fenêtre est ouverte.
struct CelebrationView: View {
    let celebration: ProgressStore.Celebration
    let onContinue: () -> Void

    var body: some View {
        ZStack {
            Color.white.opacity(0.82)
            VStack(spacing: 14) {
                ZStack {
                    AnimationView(animation: .confetti, playback: .once).frame(width: 300, height: 300)
                    AnimationView(animation: .mascotHappy, playback: .once).frame(width: 130, height: 130)
                }
                .frame(height: 170)
                if case .achievement(let achievement) = celebration {
                    AchievementMedal(achievement: achievement, unlocked: true, size: 56)
                }
                Text(celebration.title).headline(28).multilineTextAlignment(.center)
                Text(celebration.detail).font(AppFont.font(15)).foregroundStyle(Theme.secondaryText)
                    .multilineTextAlignment(.center)
                Button("Continuer", action: onContinue)
                    .buttonStyle(PrimaryButtonStyle())
                    .keyboardShortcut(.defaultAction)
                    .padding(.top, 6)
            }
            .padding(36)
            .frame(width: 400)
            .background(RoundedRectangle(cornerRadius: 28).fill(Color.white))
            .overlay(RoundedRectangle(cornerRadius: 28).stroke(Theme.border))
            .shadow(color: Theme.lime950.opacity(0.12), radius: 30, y: 14)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(celebration.title)
    }
}

extension ProgressStore.Celebration {
    var title: String {
        switch self {
        case .achievement(let achievement): achievement.title
        case .goal: "Objectif du jour atteint"
        case .level(let number): "Niveau \(number)"
        }
    }

    var detail: String {
        switch self {
        case .achievement(let achievement): "Nouveau badge\u{00A0}: \(achievement.detail.lowercasedFirst)."
        case .goal: "\(DailyGoal.defaultTarget) mots dictés aujourd’hui. La série continue."
        case .level: "Vous montez d’un niveau. Continuez à dicter\u{00A0}!"
        }
    }
}

private extension String {
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}
