import SouffleCore
import SwiftUI

/// Insights : vitesse, temps gagné, régularité et apps, sur tout l'historique.
struct InsightsPane: View {
    let model: HomeModel

    var body: some View {
        let insights = model.insights
        let shown = model.revealedTab == .insights
        VStack(alignment: .leading, spacing: 24) {
            PaneHeader(title: "Insights", subtitle: "Depuis votre première dictée.").reveal(shown)
            HStack(spacing: 14) {
                StatCard(label: "Temps gagné", number: insights.minutesSaved, format: Self.duration,
                         caption: "par rapport à la frappe (40 mots/min)", highlighted: true, shown: shown)
                    .reveal(shown, order: 1)
                StatCard(label: "Vitesse", number: insights.wordsPerMinute, caption: "mots par minute de parole", shown: shown)
                    .reveal(shown, order: 2)
                let streak = model.progress.streak()
                StatCard(label: "Série", number: streak,
                         caption: streak > 1 ? "jours d’affilée" : "jour d’affilée", shown: shown)
                    .reveal(shown, order: 3)
                StatCard(label: "Total", number: insights.totalWords, caption: "mots en \(insights.totalDictations) dictées", shown: shown)
                    .reveal(shown, order: 4)
            }
            .frame(height: 130)
            TopApps(apps: insights.topApps, shown: shown).reveal(shown, order: 5)
            AchievementsRow(unlocked: model.progress.snapshot.unlocked, shown: shown).reveal(shown, order: 6)
        }
    }

    static func duration(_ minutes: Int) -> String {
        minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h \(String(format: "%02d", minutes % 60))"
    }
}

private struct TopApps: View {
    let apps: [DictationInsights.AppShare]
    let shown: Bool

    var body: some View {
        let maximum = max(apps.first?.words ?? 1, 1)
        VStack(alignment: .leading, spacing: 14) {
            Text("Où vous dictez").font(AppFont.font(15, .semibold))
            if apps.isEmpty {
                Text("Vos apps apparaîtront ici après quelques dictées.")
                    .font(AppFont.font(14)).foregroundStyle(Theme.secondaryText)
            }
            ForEach(Array(apps.enumerated()), id: \.element.name) { index, app in
                HStack(spacing: 14) {
                    Text(app.name).font(AppFont.font(13, .medium)).frame(width: 130, alignment: .leading).lineLimit(1)
                    GeometryReader { proxy in
                        Capsule().fill(Theme.lime400)
                            .frame(width: shown ? max(8, proxy.size.width * CGFloat(app.words) / CGFloat(maximum)) : 8)
                            .animation(Motion.reveal.delay(0.35 + Double(index) * 0.06), value: shown)
                    }
                    .frame(height: 10)
                    Text(app.words.formatted()).font(AppFont.font(12)).foregroundStyle(Theme.secondaryText)
                        .frame(width: 60, alignment: .trailing)
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surfaceCard(cornerRadius: 20)
    }
}
