import SouffleCore
import SwiftUI

/// Progression : le niveau, la série et le record, l'activité des derniers mois, où l'on dicte, ce que Souffle
/// fait gagner, et les badges. La page défile.
struct ProgressPane: View {
    let model: HomeModel

    var body: some View {
        ScrollView {
            ProgressContent(model: model)
        }
        .scrollIndicators(.never)
    }
}

/// Contenu de la page, séparé de son défilement pour pouvoir être rendu en image (ScreenRenderer).
struct ProgressContent: View {
    let model: HomeModel

    var body: some View {
        let insights = model.insights
        let progress = model.progress
        let shown = model.revealedTab == .progress
        VStack(alignment: .leading, spacing: PaneLayout.cardSpacing) {
            PaneHeader(title: "Progression", subtitle: "Chaque mot dicté vous fait avancer.")
                .padding(.bottom, PaneLayout.headerSpacing - PaneLayout.cardSpacing).reveal(shown)
            HStack(spacing: PaneLayout.cardSpacing) {
                LevelCard(level: progress.level, shown: shown).reveal(shown, order: 1)
                StreakCard(current: progress.streak(), longest: progress.longestStreak(), shown: shown).reveal(shown, order: 2)
            }
            .fixedSize(horizontal: false, vertical: true)
            ActivityCalendarCard(calendar: progress.activity(weeks: 53), goal: progress.goal().target,
                                 hovered: model.hoveredActivityDay, shown: shown) { model.hoveredActivityDay = $0 }
                .reveal(shown, order: 3)
            HStack(spacing: PaneLayout.cardSpacing) {
                UsageCard(usage: progress.usage, shown: shown)
                VStack(spacing: PaneLayout.cardSpacing) {
                    HStack(spacing: PaneLayout.cardSpacing) {
                        StatCard(label: "Temps gagné", number: insights.minutesSaved, format: ProgressPane.duration,
                                 caption: "par rapport à la frappe", shown: shown)
                        StatCard(label: "Vitesse", number: insights.wordsPerMinute, caption: "mots par minute", shown: shown)
                    }
                    HStack(spacing: PaneLayout.cardSpacing) {
                        StatCard(label: "Mots dictés", number: progress.view.words,
                                 caption: "en \(progress.view.dictations.formatted()) dictées", shown: shown)
                        StatCard(label: "Apps", number: progress.view.appCount,
                                 caption: insights.topApps.first.map { "\($0.name) en tête" } ?? "où vous dictez", shown: shown)
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .reveal(shown, order: 4)
            AchievementsRow(unlocked: progress.view.unlocked, shown: shown).reveal(shown, order: 5)
            Text(ProgressPane.whereKept(model))
                .font(AppFont.font(13)).foregroundStyle(Theme.secondaryText)
                .reveal(shown, order: 5)
        }
        .padding(.bottom, 24)
    }
}

extension ProgressPane {
    /// Connecté, ou déjà envoyée à un compte : la progression est gardée avec lui.
    static func isWithAccount(_ model: HomeModel) -> Bool {
        model.account.hasSession || model.progress.belongsToAnAccount
    }

    /// Où la progression est gardée, en une ligne : la Progression et Confidentialité disent la même chose. Une remise
    /// à zéro qui attend le serveur le dit à la place.
    static func whereKept(_ model: HomeModel) -> String {
        if model.progress.erasePending {
            // Déconnecté, l'effacement attend la prochaine connexion à ce compte, pas seulement le réseau.
            return model.account.hasSession
                ? "Remise à zéro en attente\u{00A0}: elle s’appliquera à votre compte dès que Souffle pourra joindre le serveur."
                : "Remise à zéro en attente\u{00A0}: elle s’appliquera à votre compte à votre prochaine connexion."
        }
        return isWithAccount(model)
            ? "Votre progression est gardée avec votre compte\u{00A0}: des nombres et des dates, jamais un texte."
            : "Votre progression reste sur ce Mac\u{00A0}: des nombres et des dates, jamais un texte."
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
        .background(RoundedRectangle(cornerRadius: CardCorner.figure).fill(Theme.lime200))
    }

    private var caption: String {
        guard let needed = level.wordsForLevel else { return "Niveau maximum atteint" }
        let left = needed - level.wordsIntoLevel
        return "Encore \(left.formatted()) mots pour le niveau \(level.number + 1)"
    }
}

/// La série en cours, la flamme, et le record : la plus longue série jamais tenue.
private struct StreakCard: View {
    let current: Int
    let longest: Int
    let shown: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                AnimationView(animation: .flame).frame(width: 34, height: 34)
                    .saturation(current > 0 ? 1 : 0).opacity(current > 0 ? 1 : 0.45)
                Text("Série").font(AppFont.font(13, .medium)).foregroundStyle(Theme.secondaryText)
            }
            Text(current > 1 ? "\(shown ? current : 0) jours d’affilée" : current == 1 ? "1 jour" : "Pas encore de série")
                .headline(26)
                .contentTransition(.numericText()).animation(Motion.count, value: shown)
            Text(longest > current ? "Record\u{00A0}: \(longest) jours. Une dictée par jour suffit." : "C’est votre record. Une dictée par jour suffit.")
                .font(AppFont.font(12)).foregroundStyle(Theme.secondaryText)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .surfaceCard(cornerRadius: CardCorner.figure)
    }
}
