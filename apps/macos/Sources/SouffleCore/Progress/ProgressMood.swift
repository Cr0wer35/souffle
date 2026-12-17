import Foundation

/// L'humeur du jour, d'où découlent la phrase d'accueil et l'animation de la mascotte.
public enum ProgressMood: Equatable, Sendable {
    /// Aucune dictée encore.
    case firstTime
    /// Série en cours d'hier, rien aujourd'hui : la mascotte s'endort.
    case streakWaiting(days: Int)
    /// Objectif du jour atteint.
    case goalReached
    /// En route vers l'objectif.
    case onTheWay(wordsLeft: Int)

    public init(snapshot: ProgressSnapshot, goal: DailyGoal, now: Date, calendar: Calendar) {
        if snapshot.dictations == 0 {
            self = .firstTime
        } else if goal.isReached {
            self = .goalReached
        } else if Streak.isWaiting(snapshot.activeDays, now: now, calendar: calendar) {
            self = .streakWaiting(days: snapshot.streak(now: now, calendar: calendar))
        } else {
            self = .onTheWay(wordsLeft: goal.target - goal.wordsToday)
        }
    }

    public var title: String {
        switch self {
        case .firstTime: "Bienvenue\u{00A0}!"
        case .streakWaiting(let days): days > 1 ? "Votre série de \(days) jours vous attend" : "Votre série vous attend"
        case .goalReached: "Objectif du jour atteint"
        case .onTheWay: "Bonjour\u{00A0}!"
        }
    }

    /// `dictationKey` : la touche à maintenir, nommée dans la phrase de bienvenue.
    public func subtitle(dictationKey: DictationKey) -> String {
        switch self {
        case .firstTime: "Maintenez \(dictationKey.label) dans n’importe quelle app, parlez, relâchez."
        case .streakWaiting: "Une dictée aujourd’hui suffit pour la garder."
        case .goalReached: "Bravo. À demain pour faire grandir la série."
        case .onTheWay(let left): left == 1 ? "Encore 1 mot pour l’objectif du jour." : "Encore \(left) mots pour l’objectif du jour."
        }
    }
}
