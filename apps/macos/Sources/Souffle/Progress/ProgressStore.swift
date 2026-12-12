import Foundation
import Observation
import SouffleCore

/// La progression du jeu (mots, jours, apps, badges), dans son propre fichier : vider l'historique la garde.
/// ~/Library/Application Support/Souffle/progress.json. Aucun texte dicté n'y est écrit.
@MainActor
@Observable
final class ProgressStore {
    /// Une célébration à montrer dans la fenêtre principale, la prochaine fois qu'elle est visible.
    enum Celebration: Equatable {
        case achievement(Achievement)
        case goal
        case level(Int)
    }

    private(set) var snapshot: ProgressSnapshot
    /// File d'attente : ce qui a été gagné pendant que la fenêtre était fermée est fêté à l'ouverture.
    private(set) var pending: [Celebration] = []

    @ObservationIgnored private let fileURL: URL
    @ObservationIgnored private let calendar: Calendar

    init(directory: URL = SouffleDatabase.defaultDirectory, seed: [DictationRecord] = [], calendar: Calendar = .current) {
        fileURL = directory.appendingPathComponent("progress.json")
        self.calendar = calendar
        if let loaded = Self.load(fileURL) {
            snapshot = loaded
        } else {
            // Premier lancement avec le jeu : on part de l'historique existant, sans rien célébrer.
            var seeded = ProgressSnapshot()
            for record in seed.sorted(by: { $0.date < $1.date }) {
                seeded.record(words: record.words, appName: record.appName, at: record.date, calendar: calendar)
            }
            snapshot = seeded
            save()
        }
    }

    func record(words: Int, appName: String?, style: AppStyle, at date: Date = Date()) {
        let change = snapshot.record(words: words, appName: appName, style: style, at: date, calendar: calendar)
        pending += change.newAchievements.map(Celebration.achievement)
        if change.levelUp { pending.append(.level(Level(totalWords: snapshot.words).number)) }
        if change.goalJustReached { pending.append(.goal) }
        save()
    }

    /// La prochaine célébration, retirée de la file.
    func popCelebration() -> Celebration? {
        pending.isEmpty ? nil : pending.removeFirst()
    }

    /// Repart de zéro. Le fichier vide reste : sans lui, le prochain lancement repartirait de l'historique.
    func reset() {
        snapshot = ProgressSnapshot()
        pending = []
        save()
        Log.history.info("Progress reset")
    }

    // MARK: - Lecture pour l'interface

    var level: Level { Level(totalWords: snapshot.words) }
    func goal(now: Date = Date()) -> DailyGoal { DailyGoal(wordsToday: snapshot.wordsToday(now: now, calendar: calendar)) }
    func streak(now: Date = Date()) -> Int { snapshot.streak(now: now, calendar: calendar) }
    func longestStreak() -> Int { Streak.longest(snapshot.activeDays, calendar: calendar) }
    /// Les jours actifs dont les mots ne sont plus gardés (avant la version qui garde un an) comptent au plus bas
    /// niveau : le calendrier montre qu'on a dicté ce jour-là, sans inventer combien.
    func activity(weeks: Int, now: Date = Date()) -> ActivityCalendar {
        var words = snapshot.wordsByDay
        for day in snapshot.activeDays where words[day] == nil { words[day] = 1 }
        return ActivityCalendar(words: words, dictations: snapshot.dictationsByDay, weeks: weeks, now: now, calendar: calendar)
    }
    var usage: UsageByStyle { UsageByStyle(counts: snapshot.dictationsByStyle) }
    func isStreakWaiting(now: Date = Date()) -> Bool { Streak.isWaiting(snapshot.activeDays, now: now, calendar: calendar) }

    // MARK: - Fichier

    private static func load(_ url: URL) -> ProgressSnapshot? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        do {
            return try JSONDecoder().decode(ProgressSnapshot.self, from: data)
        } catch {
            Log.history.error("Progress unreadable, starting over: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(snapshot).write(to: fileURL, options: .atomic)
        } catch {
            Log.history.error("Progress not saved: \(error.localizedDescription, privacy: .public)")
        }
    }
}
