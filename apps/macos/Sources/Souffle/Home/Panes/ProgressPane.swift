import SouffleCore
import SwiftUI

/// Progression : le niveau, la série de la semaine, ce que Souffle vous fait gagner, et les badges.
struct ProgressPane: View {
    let model: HomeModel

    var body: some View {
        let insights = model.insights
        let progress = model.progress
        let shown = model.revealedTab == .progress
        VStack(alignment: .leading, spacing: 18) {
            PaneHeader(title: "Progression", subtitle: "Chaque mot dicté vous fait avancer.").reveal(shown)
            HStack(spacing: 14) {
                LevelCard(level: progress.level, shown: shown).reveal(shown, order: 1)
                StreakWeekCard(progress: progress, shown: shown).reveal(shown, order: 2)
            }
            .frame(height: 150)
            HStack(spacing: 14) {
                StatCard(label: "Temps gagné", number: insights.minutesSaved, format: Self.duration,
                         caption: "par rapport à la frappe", shown: shown)
                    .reveal(shown, order: 3)
                StatCard(label: "Vitesse", number: insights.wordsPerMinute, caption: "mots par minute", shown: shown)
                    .reveal(shown, order: 4)
                StatCard(label: "Mots dictés", number: progress.snapshot.words,
                         caption: "en \(progress.snapshot.dictations.formatted()) dictées", shown: shown)
                    .reveal(shown, order: 5)
                StatCard(label: "Apps", number: progress.snapshot.apps.count,
                         caption: insights.topApps.first.map { "\($0.name) en tête" } ?? "où vous dictez", shown: shown)
                    .reveal(shown, order: 6)
            }
            .frame(height: 138)
            AchievementsRow(unlocked: progress.snapshot.unlocked, shown: shown).reveal(shown, order: 7)
        }
    }

    static func duration(_ minutes: Int) -> String {
        minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h \(String(format: "%02d", minutes % 60))"
    }
}

/// Le niveau en grand, sa barre, et ce qu'il reste pour le suivant.
private struct LevelCard: View {
    let level: Level
    let shown: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Niveau").font(AppFont.font(13, .medium)).foregroundStyle(Theme.lime950.opacity(0.75))
            Text((shown ? level.number : 1).formatted()).headline(40).foregroundStyle(Theme.lime950)
                .contentTransition(.numericText()).animation(Motion.count, value: shown)
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.7))
                    Capsule().fill(Theme.lime600)
                        .frame(width: shown ? max(10, proxy.size.width * level.fraction) : 10)
                        .animation(Motion.reveal.delay(0.25), value: shown)
                }
            }
            .frame(height: 10)
            Text(caption).font(AppFont.font(12)).foregroundStyle(Theme.lime950.opacity(0.75))
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 22).fill(Theme.lime200))
    }

    private var caption: String {
        guard let needed = level.wordsForLevel else { return "Niveau maximum atteint" }
        let left = needed - level.wordsIntoLevel
        return "Encore \(left.formatted()) mots pour le niveau \(level.number + 1)"
    }
}

/// La série et les 7 derniers jours : une pastille citron par jour dicté, la flamme sur aujourd'hui.
private struct StreakWeekCard: View {
    let progress: ProgressStore
    let shown: Bool

    var body: some View {
        let now = Date()
        let streak = progress.streak(now: now)
        let week = Streak.week(progress.snapshot.activeDays, now: now, calendar: .current)
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                AnimationView(animation: .flame).frame(width: 30, height: 30)
                    .saturation(streak > 0 ? 1 : 0).opacity(streak > 0 ? 1 : 0.45)
                Text(streak > 1 ? "\(streak) jours d’affilée" : streak == 1 ? "1 jour" : "Pas encore de série")
                    .headline(22)
            }
            HStack(spacing: 8) {
                ForEach(Array(week.enumerated()), id: \.offset) { index, entry in
                    VStack(spacing: 6) {
                        Circle()
                            .fill(entry.active ? Theme.lime400 : Theme.surface)
                            .overlay(Circle().stroke(index == week.count - 1 ? Theme.lime600 : Theme.border,
                                                     lineWidth: index == week.count - 1 ? 2 : 1))
                            .overlay {
                                if entry.active {
                                    Image(systemName: "checkmark").font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(Theme.lime950)
                                }
                            }
                            .frame(width: 30, height: 30)
                            .scaleEffect(shown ? 1 : 0.5)
                            .animation(Motion.reveal.delay(0.2 + Double(index) * Motion.stagger), value: shown)
                        Text(Self.weekday(entry.day))
                            .font(AppFont.font(11, index == week.count - 1 ? .semibold : .regular))
                            .foregroundStyle(Theme.secondaryText)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .help("Une dictée par jour suffit à garder la série.")
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .surfaceCard(cornerRadius: 22)
    }

    /// Initiale du jour en français : L, M, M, J, V, S, D.
    private static func weekday(_ day: DayKey) -> String {
        day.noon(calendar: .current).formatted(.dateTime.weekday(.narrow).locale(Locale(identifier: "fr_FR")))
    }
}
