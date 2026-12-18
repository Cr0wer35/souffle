import Foundation
import Observation
import SouffleCore

/// La progression du jeu (mots, jours, apps, badges), dans son propre fichier : vider l'historique la garde. Le seul à
/// écrire ~/Library/Application Support/Souffle/progress.json, qui garde aussi le dernier total du compte et ce qui
/// n'est pas encore envoyé (`ProgressLedger`). Aucun texte dicté n'y est écrit.
@MainActor
@Observable
final class ProgressStore {
    /// Une célébration à montrer dans la fenêtre principale, la prochaine fois qu'elle est visible.
    enum Celebration: Equatable {
        case achievement(Achievement)
        case goal
        case level(Int)
    }

    /// Ce que les écrans montrent : le total du compte et ce que ce Mac n'a pas encore envoyé.
    private(set) var view: ProgressView
    /// File d'attente : ce qui a été gagné pendant que la fenêtre était fermée est fêté à l'ouverture.
    private(set) var pending: [Celebration] = []

    @ObservationIgnored private(set) var ledger: ProgressLedger
    /// Après « Remettre à zéro » connecté : l'effacement part tout de suite s'il le peut.
    @ObservationIgnored var onErasedEverywhere: (() -> Void)?
    @ObservationIgnored private let fileURL: URL
    @ObservationIgnored private let calendar: Calendar

    init(directory: URL = SouffleDatabase.defaultDirectory, seed: [DictationRecord] = [], calendar: Calendar = .current) {
        fileURL = directory.appendingPathComponent("progress.json")
        self.calendar = calendar
        let loaded = Self.load(fileURL)
        ledger = loaded ?? Self.seeded(from: seed, calendar: calendar)
        view = ledger.view(calendar: calendar)
        if loaded == nil { save() }
    }

    /// Premier lancement avec le jeu : on part de l'historique existant, sans rien célébrer. L'historique ne garde pas le
    /// style : ces dictées comptent comme neutres.
    private static func seeded(from records: [DictationRecord], calendar: Calendar) -> ProgressLedger {
        var ledger = ProgressLedger()
        for record in records.sorted(by: { $0.date < $1.date }) {
            ledger.record(words: record.words, app: record.appName, style: .neutral, at: record.date, calendar: calendar)
        }
        return ledger
    }

    func record(words: Int, appName: String?, style: AppStyle, at date: Date = Date()) {
        let change = ledger.record(words: words, app: appName, style: style, at: date, calendar: calendar)
        changed()
        pending += change.newAchievements.map(Celebration.achievement)
        if change.levelUp { pending.append(.level(level.number)) }
        if change.goalJustReached { pending.append(.goal) }
    }

    /// Les changements venus du serveur (`ProgressSync`) : le fichier et les écrans suivent.
    @discardableResult
    func update<Result>(_ change: (inout ProgressLedger) -> Result) -> Result {
        let result = change(&ledger)
        changed()
        return result
    }

    /// La prochaine célébration, retirée de la file.
    func popCelebration() -> Celebration? {
        pending.isEmpty ? nil : pending.removeFirst()
    }

    /// « Remettre à zéro » connecté : ici tout de suite, et sur tous les Mac du compte dès que le serveur répond. Le
    /// fichier vide reste : sans lui, le prochain lancement repartirait de l'historique.
    func eraseEverywhere() {
        erase { $0.eraseEverywhere() }
        onErasedEverywhere?()
    }

    /// « Remettre à zéro » sans connexion : ce Mac seul.
    func eraseHere() {
        erase { $0.eraseHere() }
    }

    private func erase(_ change: (inout ProgressLedger) -> Void) {
        update(change)
        pending = []
        Log.history.info("Progress reset")
    }

    // MARK: - Lecture pour l'interface

    var level: Level { Level(totalWords: view.words) }
    func goal(now: Date = Date()) -> DailyGoal { DailyGoal(wordsToday: view.wordsToday(now: now, calendar: calendar)) }
    func streak(now: Date = Date()) -> Int { view.streak(now: now, calendar: calendar) }
    func longestStreak() -> Int { view.longestStreak(calendar: calendar) }
    func activity(weeks: Int, now: Date = Date()) -> ActivityCalendar { view.activity(weeks: weeks, now: now, calendar: calendar) }
    var usage: UsageByStyle { view.usage }
    func isStreakWaiting(now: Date = Date()) -> Bool { view.isStreakWaiting(now: now, calendar: calendar) }

    // MARK: - Fichier

    /// Le fichier d'avant les comptes se lit aussi : il devient le premier lot du premier compte connecté.
    private static func load(_ url: URL) -> ProgressLedger? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        do {
            return try JSONDecoder().decode(ProgressLedger.self, from: data)
        } catch {
            Log.history.error("Progress unreadable, starting over: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    /// Après chaque changement du registre : les écrans et le fichier suivent.
    private func changed() {
        view = ledger.view(calendar: calendar)
        save()
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(ledger).write(to: fileURL, options: .atomic)
        } catch {
            Log.history.error("Progress not saved: \(error.localizedDescription, privacy: .public)")
        }
    }
}
