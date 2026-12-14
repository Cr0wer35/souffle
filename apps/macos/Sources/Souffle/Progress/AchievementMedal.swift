import SouffleCore
import SwiftUI

/// Médaille ronde d'un badge : citron une fois gagné, grisée avant.
struct AchievementMedal: View {
    let achievement: Achievement
    let unlocked: Bool
    var size: CGFloat = 44

    var body: some View {
        ZStack {
            Circle().fill(unlocked ? Theme.lime400 : Theme.surface)
            Circle().stroke(unlocked ? Color.clear : Theme.border)
            Image(systemName: achievement.symbol)
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(unlocked ? Theme.lime950 : Theme.muted)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Les badges dans l'onglet Insights : tous visibles, pour donner envie de les gagner.
struct AchievementsRow: View {
    let unlocked: [Achievement: Date]
    let shown: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Badges").font(AppFont.font(15, .semibold))
            HStack(alignment: .top, spacing: 10) {
                ForEach(Array(Achievement.allCases.enumerated()), id: \.element) { index, achievement in
                    let isUnlocked = unlocked[achievement] != nil
                    VStack(spacing: 8) {
                        AchievementMedal(achievement: achievement, unlocked: isUnlocked)
                            .scaleEffect(shown ? 1 : 0.6)
                            .animation(Motion.reveal.delay(0.3 + Double(index) * Motion.stagger), value: shown)
                        Text(achievement.title).font(AppFont.font(12, .semibold)).lineLimit(2)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .foregroundStyle(isUnlocked ? Theme.ink : Theme.secondaryText)
                    }
                    .frame(maxWidth: .infinity)
                    .help(achievement.detail)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(achievement.title), \(achievement.detail), \(isUnlocked ? "gagné" : "à gagner")")
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surfaceCard(cornerRadius: CardCorner.figure)
    }
}

private extension Achievement {
    var symbol: String {
        switch self {
        case .firstBreath: "wind"
        case .earlyBird: "sunrise"
        case .hundredTimes: "repeat"
        case .chatterbox: "text.bubble"
        case .tourDeFrance: "map"
        case .goldenQuill: "pencil.and.scribble"
        }
    }
}
