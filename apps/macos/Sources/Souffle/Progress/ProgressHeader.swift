import SouffleCore
import SwiftUI

/// En-tête de l'Accueil : la mascotte et son humeur, la série, l'objectif du jour et le niveau.
struct ProgressHeader: View {
    let progress: ProgressStore
    let dictationKey: DictationKey
    let shown: Bool

    var body: some View {
        let now = Date()
        let goal = progress.goal(now: now)
        let mood = ProgressMood(snapshot: progress.snapshot, goal: goal, now: now, calendar: .current)
        HStack(spacing: 18) {
            AnimationView(animation: mood.animation, playback: mood.playback)
                .frame(width: 84, height: 84)
                .reveal(shown)
            VStack(alignment: .leading, spacing: 6) {
                Text(mood.title).headline(26).lineLimit(1)
                Text(mood.subtitle(dictationKey: dictationKey)).font(AppFont.font(14)).foregroundStyle(Theme.secondaryText)
            }
            .reveal(shown, order: 1)
            Spacer(minLength: 12)
            StreakChip(days: progress.streak(now: now), shown: shown).reveal(shown, order: 2)
            GoalRing(goal: goal, shown: shown).reveal(shown, order: 3)
            LevelChip(level: progress.level, shown: shown).reveal(shown, order: 4)
        }
    }
}

private extension ProgressMood {
    var animation: SouffleAnimation {
        switch self {
        case .streakWaiting: .mascotSleepy
        case .goalReached: .mascotHappy
        case .firstTime, .onTheWay: .mascotIdle
        }
    }

    /// Le saut de joie se joue une fois, puis la mascotte reste contente ; les autres humeurs bouclent.
    var playback: AnimationView.Playback { self == .goalReached ? .once : .loop }
}

private struct StreakChip: View {
    let days: Int
    let shown: Bool

    var body: some View {
        VStack(spacing: 2) {
            AnimationView(animation: .flame).frame(width: 30, height: 30)
                .saturation(days > 0 ? 1 : 0).opacity(days > 0 ? 1 : 0.45)
            Text((shown ? days : 0).formatted()).headline(22)
                .contentTransition(.numericText()).animation(Motion.count, value: shown)
            Text(days > 1 ? "jours" : "jour").font(AppFont.font(11)).foregroundStyle(Theme.secondaryText)
        }
        .frame(width: 64)
        .help("Jours d’affilée avec au moins une dictée")
    }
}

/// Anneau de l'objectif du jour : il se remplit à l'arrivée sur l'onglet.
private struct GoalRing: View {
    let goal: DailyGoal
    let shown: Bool

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Circle().stroke(Theme.lime100, lineWidth: 7)
                Circle()
                    .trim(from: 0, to: shown ? goal.fraction : 0)
                    .stroke(goal.isReached ? Theme.lime400 : Theme.lime600, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(Motion.count.delay(0.2), value: shown)
                if goal.isReached {
                    Image(systemName: "checkmark").font(.system(size: 16, weight: .bold)).foregroundStyle(Theme.lime950)
                } else {
                    Text(goal.wordsToday.formatted()).font(AppFont.font(13, .semibold))
                }
            }
            .frame(width: 52, height: 52)
            Text("sur \(goal.target) mots").font(AppFont.font(11)).foregroundStyle(Theme.secondaryText)
        }
        .frame(width: 84)
        .help("Objectif du jour")
    }
}

private struct LevelChip: View {
    let level: Level
    let shown: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Niveau \(level.number)").font(AppFont.font(14, .semibold))
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.lime100)
                    Capsule().fill(Theme.lime400)
                        .frame(width: shown ? max(8, proxy.size.width * level.fraction) : 8)
                        .animation(Motion.reveal.delay(0.3), value: shown)
                }
            }
            .frame(height: 8)
            Text(level.wordsForLevel.map { "\(level.wordsIntoLevel.formatted()) / \($0.formatted()) mots" } ?? "Niveau maximum")
                .font(AppFont.font(11)).foregroundStyle(Theme.secondaryText)
        }
        .frame(width: 110)
    }
}
