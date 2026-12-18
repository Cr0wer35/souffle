import Foundation
import Observation
import SouffleCore

/// La progression du jeu (mots, jours, apps, badges), dans son propre fichier : vider l'historique la garde. Le seul à
/// écrire ~/Library/Application Support/Souffle/progress-ledger.json, qui garde aussi le dernier total du compte et ce
/// qui n'est pas encore envoyé (`ProgressLedger`). progress.json, celui des versions d'avant, n'est que lu, une fois,
/// pour migrer, jamais réécrit : une version plus ancienne relancée le retrouve tel quel, sauf après une remise à zéro
/// ou la suppression du compte, qui l'effacent. Aucun texte dicté n'y est écrit.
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
    /// Déjà envoyée à un compte : gardée avec lui, même déconnecté.
    private(set) var belongsToAnAccount: Bool
    /// Remise à zéro ici ; l'effacement sur le compte attend le serveur.
    private(set) var erasePending: Bool

    /// Observé : « Remettre à zéro » se rallume dès que le total a dit le compte de la connexion.
    private(set) var ledger: ProgressLedger
    /// Après « Remettre à zéro » : l'effacement part tout de suite s'il le peut.
    @ObservationIgnored var onErasedEverywhere: (() -> Void)?
    @ObservationIgnored private let fileURL: URL
    @ObservationIgnored private let legacyURL: URL
    @ObservationIgnored private let calendar: Calendar

    /// `seed` : l'historique, d'où part la progression quand aucun des deux fichiers n'existe.
    init(directory: URL = SouffleDatabase.defaultDirectory, seed: [DictationRecord] = [], calendar: Calendar = .current) {
        fileURL = directory.appendingPathComponent("progress-ledger.json")
        legacyURL = directory.appendingPathComponent("progress.json")
        self.calendar = calendar
        let file = try? Data(contentsOf: fileURL)
        let loaded: ProgressLedger
        do {
            loaded = try .loaded(ledger: file, legacy: try? Data(contentsOf: legacyURL), history: seed, calendar: calendar,
                                 now: Date())
        } catch {
            // Ni migration ni historique : ils ont déjà été comptés dans ce fichier, et le seraient deux fois.
            Log.history.error("Progress unreadable, starting over: \(error.localizedDescription, privacy: .public)")
            loaded = ProgressLedger()
        }
        ledger = loaded
        view = loaded.view
        belongsToAnAccount = loaded.belongsToAnAccount
        erasePending = loaded.state == .erasePending
        if file == nil { save() }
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

    /// « Remettre à zéro » se peut maintenant (`ProgressLedger.canErase`). `sessionOpen` : une connexion existe, même
    /// si le compte n'est pas encore relu.
    func canErase(sessionOpen: Bool) -> Bool {
        ledger.canErase(sessionOpen: sessionOpen)
    }

    /// « Remettre à zéro » : ici tout de suite, et sur tous les Mac du compte dès que le serveur répond. Rien, si ce
    /// n'est plus possible (`canErase`) depuis que la confirmation s'est ouverte. Le fichier vide reste : sans lui, le
    /// prochain lancement repartirait de l'historique. Celui des versions d'avant part : aucune ne relit l'ancienne
    /// progression telle quelle. Une version d'avant relancée repart pourtant de l'historique des dictées, comme à son
    /// premier lancement : effacer ce fichier ne l'empêche pas.
    func eraseEverywhere(sessionOpen: Bool) {
        guard update({ $0.eraseEverywhere(sessionOpen: sessionOpen) }) else {
            Log.history.notice("Progress not reset: the session's account is not known yet")
            return
        }
        pending = []
        removeLegacyFile()
        Log.history.info("Progress reset")
        onErasedEverywhere?()
    }

    /// Le compte de la connexion vient d'être supprimé, la session pas encore oubliée : si c'était celui de cette
    /// progression, elle part de ce Mac aussi, comme à la remise à zéro.
    func accountDeleted() {
        guard update({ $0.accountDeleted() }) else { return }
        pending = []
        removeLegacyFile()
        Log.history.info("Progress emptied: account deleted")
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

    /// Après chaque changement du registre : les écrans et le fichier suivent.
    private func changed() {
        view = ledger.view
        belongsToAnAccount = ledger.belongsToAnAccount
        erasePending = ledger.state == .erasePending
        save()
    }

    private func removeLegacyFile() {
        guard FileManager.default.fileExists(atPath: legacyURL.path) else { return }
        do {
            try FileManager.default.removeItem(at: legacyURL)
        } catch {
            Log.history.error("Old progress file not removed: \(error.localizedDescription, privacy: .public)")
        }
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
