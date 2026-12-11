import AppKit
import SouffleCore
import SwiftUI

/// Accueil : la semaine en chiffres et les dernières dictées (avec leur texte si l'utilisateur le garde).
struct HomePane: View {
    let model: HomeModel

    var body: some View {
        let stats = model.stats
        VStack(alignment: .leading, spacing: 24) {
            Text("Cette semaine").headline(30)
            HStack(spacing: 16) {
                WordsCard(words: stats.wordsThisWeek, dictations: stats.dictationsThisWeek)
                WeekBarsCard(days: stats.days)
                LatencyCard(medianMs: stats.medianLatencyMs)
            }
            .frame(height: 200)
            RecentList(records: model.recent)
        }
    }
}

private struct WordsCard: View {
    let words: Int
    let dictations: Int

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            RoundedRectangle(cornerRadius: 22).fill(Theme.lime200)
            DecorativeArcs().clipShape(RoundedRectangle(cornerRadius: 22))
            VStack(alignment: .leading, spacing: 4) {
                Text("Mots dictés").font(AppFont.font(14, .medium)).foregroundStyle(Theme.lime950.opacity(0.75))
                Spacer()
                Text(words.formatted()).headline(44).foregroundStyle(Theme.lime950)
                    .contentTransition(.numericText())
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

    var body: some View {
        let maximum = max(days.map(\.words).max() ?? 0, 1)
        VStack(alignment: .leading, spacing: 12) {
            Text("Par jour").font(AppFont.font(14, .medium))
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(Array(days.enumerated()), id: \.offset) { index, day in
                    VStack(spacing: 6) {
                        Capsule()
                            .fill(index == days.count - 1 ? Theme.lime600 : Theme.lime200)
                            .frame(height: max(6, 110 * CGFloat(day.words) / CGFloat(maximum)))
                        Text(day.start.formatted(.dateTime.weekday(.narrow)))
                            .font(AppFont.font(11)).foregroundStyle(Theme.secondaryText)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .surfaceCard(cornerRadius: 22)
    }
}

private struct LatencyCard: View {
    let medianMs: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Délai médian").font(AppFont.font(14, .medium))
            Spacer()
            Text(medianMs.map(LatencyFormat.seconds) ?? "–").headline(44)
            Text("du relâchement de fn au texte collé").font(AppFont.font(13)).foregroundStyle(Theme.secondaryText)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .surfaceCard(cornerRadius: 22)
    }
}

private struct RecentList: View {
    let records: [DictationRecord]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Récemment").font(AppFont.font(15, .semibold)).padding(.bottom, 8)
            if records.isEmpty {
                Text("Aucune dictée pour l’instant. Maintenez fn dans n’importe quelle app, parlez, relâchez.")
                    .font(AppFont.font(14)).foregroundStyle(Theme.secondaryText)
                    .padding(.vertical, 12)
            }
            ForEach(records) { record in
                HStack(spacing: 16) {
                    Text(record.date.formatted(date: .omitted, time: .shortened))
                        .font(AppFont.font(12)).foregroundStyle(Theme.secondaryText)
                        .frame(width: 52, alignment: .leading)
                    Text(record.appName ?? "App inconnue")
                        .font(AppFont.font(12, .semibold)).foregroundStyle(Theme.lime950)
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(Capsule().fill(Theme.lime100))
                    if let text = record.text {
                        Text(text).font(AppFont.font(14)).lineLimit(1).truncationMode(.tail)
                            .help(text)
                    } else {
                        Text(record.words == 1 ? "1 mot" : "\(record.words) mots").font(AppFont.font(14))
                    }
                    Spacer(minLength: 12)
                    Text(record.latencyMs.map(LatencyFormat.seconds) ?? "")
                        .font(AppFont.font(12)).foregroundStyle(Theme.secondaryText)
                    if let text = record.text {
                        CopyButton(text: text)
                    }
                }
                .padding(.vertical, 10)
                .overlay(alignment: .top) { Rectangle().fill(Theme.border).frame(height: 1) }
            }
        }
    }
}

/// Recopie le texte d'une dictée dans le presse-papiers.
private struct CopyButton: View {
    let text: String

    var body: some View {
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        } label: {
            Image(systemName: "doc.on.doc")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.secondaryText)
        }
        .buttonStyle(.plain)
        .help("Copier le texte")
    }
}

/// « 0,6 s » : un délai en secondes, à une décimale, au format local.
enum LatencyFormat {
    static func seconds(_ milliseconds: Int) -> String {
        (Double(milliseconds) / 1000).formatted(.number.precision(.fractionLength(1))) + " s"
    }
}
