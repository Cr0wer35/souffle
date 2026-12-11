import SouffleCore
import SwiftUI

/// Insights : vitesse, temps gagné, régularité et apps, sur tout l'historique.
struct InsightsPane: View {
    let model: HomeModel

    var body: some View {
        let insights = model.insights
        VStack(alignment: .leading, spacing: 24) {
            PaneHeader(title: "Insights", subtitle: "Depuis votre première dictée.")
            HStack(spacing: 14) {
                StatCard(label: "Temps gagné", value: Self.duration(insights.minutesSaved),
                         caption: "par rapport à la frappe (40 mots/min)", highlighted: true)
                StatCard(label: "Vitesse", value: insights.wordsPerMinute.map { "\($0)" } ?? "–", caption: "mots par minute de parole")
                StatCard(label: "Série", value: "\(insights.streakDays)", caption: insights.streakDays > 1 ? "jours d’affilée" : "jour d’affilée")
                StatCard(label: "Total", value: insights.totalWords.formatted(), caption: "mots en \(insights.totalDictations) dictées")
            }
            .frame(height: 150)
            TopApps(apps: insights.topApps)
        }
    }

    static func duration(_ minutes: Int) -> String {
        minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h \(String(format: "%02d", minutes % 60))"
    }
}

private struct TopApps: View {
    let apps: [DictationInsights.AppShare]

    var body: some View {
        let maximum = max(apps.first?.words ?? 1, 1)
        VStack(alignment: .leading, spacing: 14) {
            Text("Où vous dictez").font(AppFont.font(15, .semibold))
            if apps.isEmpty {
                Text("Vos apps apparaîtront ici après quelques dictées.")
                    .font(AppFont.font(14)).foregroundStyle(Theme.secondaryText)
            }
            ForEach(apps, id: \.name) { app in
                HStack(spacing: 14) {
                    Text(app.name).font(AppFont.font(13, .medium)).frame(width: 130, alignment: .leading).lineLimit(1)
                    GeometryReader { proxy in
                        Capsule().fill(Theme.lime400)
                            .frame(width: max(8, proxy.size.width * CGFloat(app.words) / CGFloat(maximum)))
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
