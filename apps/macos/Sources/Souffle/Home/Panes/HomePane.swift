import SouffleCore
import SwiftUI

/// Accueil : la semaine en chiffres et les dernières dictées (avec leur texte si l'utilisateur le garde).
struct HomePane: View {
    let model: HomeModel

    var body: some View {
        let stats = model.stats
        let shown = model.revealedTab == .home
        // Avec « À découvrir », plus haut que la plus petite fenêtre.
        ScrollIfLive {
            VStack(alignment: .leading, spacing: PaneLayout.headerSpacing) {
                if let title = model.plan.trialTitle { TrialBanner(title: title) }
                ProgressHeader(progress: model.progress, dictationKey: model.dictationKey, shown: shown)
                HStack(spacing: PaneLayout.cardSpacing) {
                    WordsCard(words: stats.wordsThisWeek, dictations: stats.dictationsThisWeek, shown: shown).reveal(shown, order: 1)
                    WeekBarsCard(days: stats.days, shown: shown).reveal(shown, order: 2)
                    LatencyCard(medianMs: stats.medianLatencyMs, dictationKey: model.dictationKey).reveal(shown, order: 3)
                }
                .frame(height: 170)
                if model.discoveries.isShown {
                    DiscoveriesCard(discoveries: model.discoveries, open: model.open) {
                        withAnimation(.easeOut(duration: 0.25)) { model.dismissDiscoveries() }
                    }
                    .reveal(shown, order: 4)
                }
                RecentList(records: model.recent, dictationKey: model.dictationKey, shown: shown) { model.tab = .history }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        // Tout essayé : elle ne revient pas, même si une réunion est supprimée plus tard.
        .onChange(of: model.discoveries.isComplete, initial: true) { _, complete in if complete { model.dismissDiscoveries() } }
    }
}

private struct WordsCard: View {
    let words: Int
    let dictations: Int
    let shown: Bool

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            RoundedRectangle(cornerRadius: CardCorner.figure).fill(Theme.lime200)
            DecorativeArcs().clipShape(RoundedRectangle(cornerRadius: CardCorner.figure))
            VStack(alignment: .leading, spacing: 4) {
                Text("Mots cette semaine").font(AppFont.font(13, .medium)).foregroundStyle(Theme.lime950.opacity(0.75))
                Spacer()
                // Le total défile depuis zéro à l'arrivée sur l'onglet.
                Text((shown ? words : 0).formatted()).headline(44).foregroundStyle(Theme.lime950)
                    .contentTransition(.numericText())
                    .animation(Motion.count, value: shown)
                Text(dictations == 1 ? "1 dictée" : "\(dictations) dictées")
                    .font(AppFont.font(13)).foregroundStyle(Theme.lime950.opacity(0.75))
            }
            .padding(20)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct WeekBarsCard: View {
    let days: [DictationStats.Day]
    let shown: Bool

    var body: some View {
        let maximum = max(days.map(\.words).max() ?? 0, 1)
        VStack(alignment: .leading, spacing: 12) {
            Text("Par jour").font(AppFont.font(13, .medium)).foregroundStyle(Theme.secondaryText)
            HStack(spacing: 8) {
                ForEach(Array(days.enumerated()), id: \.offset) { index, day in
                    VStack(spacing: 6) {
                        // La barre prend la hauteur que la carte lui laisse ; elles poussent l'une après l'autre.
                        GeometryReader { proxy in
                            Capsule()
                                .fill(index == days.count - 1 ? Theme.lime600 : Theme.lime200)
                                .frame(height: shown ? max(6, proxy.size.height * CGFloat(day.words) / CGFloat(maximum)) : 6)
                                // Dans une grande fenêtre, une barre reste une barre.
                                .frame(maxWidth: 22)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                                .animation(Motion.reveal.delay(0.2 + Double(index) * 0.04), value: shown)
                        }
                        Text(day.start.formatted(.dateTime.weekday(.narrow).locale(Locale(identifier: "fr_FR"))))
                            .font(AppFont.font(11)).foregroundStyle(Theme.secondaryText)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .surfaceCard(cornerRadius: CardCorner.figure)
    }
}

private struct LatencyCard: View {
    let medianMs: Int?
    let dictationKey: DictationKey

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Délai médian").font(AppFont.font(13, .medium)).foregroundStyle(Theme.secondaryText)
            Spacer()
            Text(medianMs.map(LatencyFormat.seconds) ?? "–").headline(44)
            Text("du relâchement de \(dictationKey.label) au texte collé").font(AppFont.font(13)).foregroundStyle(Theme.secondaryText)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .surfaceCard(cornerRadius: CardCorner.figure)
    }
}

private struct RecentList: View {
    let records: [DictationRecord]
    let dictationKey: DictationKey
    let shown: Bool
    let showAll: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Récemment").font(AppFont.font(15, .semibold))
                Spacer()
                if !records.isEmpty {
                    Button("Tout voir", action: showAll).buttonStyle(.plain)
                        .font(AppFont.font(13, .semibold)).foregroundStyle(Theme.lime700)
                }
            }
            .reveal(shown, order: 4)
            if records.isEmpty {
                Text("Aucune dictée pour l’instant. Maintenez \(dictationKey.label) dans n’importe quelle app, parlez, relâchez.")
                    .font(AppFont.font(14)).foregroundStyle(Theme.secondaryText)
                    .padding(.vertical, 12)
            } else {
                RowGroup {
                    ForEach(Array(records.enumerated()), id: \.element.id) { index, record in
                        if index > 0 { RowDivider() }
                        RecentRow(record: record).reveal(shown, order: 5 + index)
                    }
                }
            }
        }
    }
}

/// Une dictée récente, sur une ligne.
private struct RecentRow: View {
    let record: DictationRecord

    var body: some View {
        HStack(spacing: 16) {
            Text(record.date.formatted(date: .omitted, time: .shortened))
                .font(AppFont.font(13)).monospacedDigit().foregroundStyle(Theme.secondaryText)
                .frame(width: 52, alignment: .leading)
            Tag(text: record.appName ?? "App inconnue", truncates: true)
                // Colonne de largeur fixe : les textes commencent tous au même endroit.
                .frame(width: 112, alignment: .leading)
                .help(record.appName ?? "App inconnue")
            if let text = record.text {
                Text(text).font(AppFont.font(14)).lineLimit(1).truncationMode(.tail)
                    .help(text)
            } else {
                Text(record.words == 1 ? "1 mot" : "\(record.words) mots").font(AppFont.font(14))
            }
            Spacer(minLength: 12)
            Text(record.latencyMs.map(LatencyFormat.seconds) ?? "")
                .font(AppFont.font(12)).monospacedDigit().foregroundStyle(Theme.secondaryText)
            if let text = record.text {
                CopyTextButton(text: text)
            }
        }
        .padding(.leading, RowDivider.inset).padding(.trailing, 12).frame(height: 40)
    }
}

/// « 0,6 s » : un délai en secondes, à une décimale, au format local.
enum LatencyFormat {
    static func seconds(_ milliseconds: Int) -> String {
        (Double(milliseconds) / 1000).formatted(.number.precision(.fractionLength(1))) + " s"
    }
}
