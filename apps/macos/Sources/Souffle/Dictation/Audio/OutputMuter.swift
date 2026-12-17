import CoreAudio
import Foundation
import SouffleCore

/// Coupe le son du Mac pendant une dictée, puis le rend comme il était (`OutputMuteKeeper`).
/// Core Audio peut répondre lentement (casque Bluetooth) : tout passe par une file à part, dans l'ordre des appels.
/// `@unchecked Sendable` : l'état (`keeper`, les essais) n'est touché que sur cette file.
final class OutputMuter: @unchecked Sendable {
    private static let recordsKey = "outputCutsWhileDictating"
    private static let retryDelay: DispatchTimeInterval = .milliseconds(500)
    private static let maxRetries = 10
    /// Un peu plus que la durée demandée, pour que la relecture ne tombe pas juste avant.
    private static let recheckDelay: DispatchTimeInterval = .milliseconds(Int(OutputMuteRule.heardLongEnough * 1000) + 50)
    /// Un casque qui revient s'annonce plusieurs fois, peut-être avant d'avoir retrouvé son réglage muet : on le laisse
    /// s'installer avant de le lire.
    private static let settleDelay: DispatchTimeInterval = .seconds(1)
    /// Une sortie bloquée ne retient pas la fermeture de l'app : le prochain lancement rendra le son.
    private static let quitBudget: DispatchTimeInterval = .seconds(1)

    private let queue = DispatchQueue(label: "com.cr0wer35.souffle.output-muter", qos: .userInitiated)
    private var keeper = OutputMuteKeeper(outputs: SystemOutputs(), saved: OutputMuter.savedRecords, now: Date(),
                                          save: { OutputMuter.savedRecords = $0 })

    /// Sorties dont les changements de son sont déjà écoutés, une fois par branchement.
    private var watched: Set<AudioObjectID> = []
    private var retriesLeft = maxRetries
    private var scheduledGiveBack: DispatchWorkItem?

    /// Au lancement : rend ce qu'un arrêt brutal a laissé coupé, et guette le retour des sorties débranchées.
    func start() {
        SystemOutputs.onDevicesChanged(queue: queue) { [weak self] in self?.devicesChanged() }
        queue.async { self.giveBackPending() }
    }

    func mute() {
        queue.async {
            self.retriesLeft = Self.maxRetries
            switch self.keeper.dictationStarted(at: Date()) {
            case .cut: self.giveBackPending()
            case .alreadySilent: break
            case .noControl: Log.audio.notice("Output has no mute and no volume: sound left on while dictating")
            case .refused: Log.audio.notice("Output refused to be muted")
            case .noOutput: Log.audio.notice("No output to mute")
            }
        }
    }

    func restore() {
        queue.async {
            self.keeper.dictationEnded(at: Date())
            self.retriesLeft = Self.maxRetries
            self.scheduleNextRead()
        }
    }

    /// À l'arrêt de l'app : le son est rendu avant que le processus ne se termine.
    func restoreBeforeQuitting() {
        let done = DispatchSemaphore(value: 0)
        queue.async {
            self.keeper.dictationEnded(at: Date())
            done.signal()
        }
        if done.wait(timeout: .now() + Self.quitBudget) == .timedOut {
            Log.audio.error("Output did not answer before quitting")
        }
    }

    /// L'utilisateur peut toucher au son pendant qu'il est coupé, et l'appareil prendre le réglage après coup : les deux
    /// se voient au moment où ils arrivent.
    private func watchCutOutputs() {
        for uid in keeper.records.map(\.deviceUID) {
            guard let output = OutputDevice.connected(uid: uid), watched.insert(output.id).inserted else { continue }
            output.onSoundChanged(queue: queue) { [weak self] in
                self?.keeper.soundChanged(on: uid, at: Date())
                self?.scheduleNextRead()
            }
        }
    }

    private func devicesChanged() {
        guard !keeper.records.isEmpty else { return }
        keeper.noteUnplugged()
        retriesLeft = Self.maxRetries
        scheduleGiveBack(after: Self.settleDelay)
    }

    /// Écoute avant de lire : un changement entre les deux n'est pas perdu. Pendant une dictée, rien n'est rendu.
    private func giveBackPending() {
        watchCutOutputs()
        keeper.giveBackPending(at: Date())
        scheduleNextRead()
    }

    private func scheduleNextRead() {
        guard keeper.awaitsRecheck || keeper.needsRetry else { return }
        guard retriesLeft > 0 else {
            guard keeper.needsRetry else { return }
            keeper.giveUp()
            if keeper.needsRetry { Log.audio.error("Output could not be turned back on") }
            return
        }
        scheduleGiveBack(after: keeper.awaitsRecheck ? Self.recheckDelay : Self.retryDelay)
    }

    /// Un seul essai en attente, le dernier demandé : plusieurs retarderaient la coupure suivante, qui passe par la même
    /// file.
    private func scheduleGiveBack(after delay: DispatchTimeInterval) {
        scheduledGiveBack?.cancel()
        let giveBack = DispatchWorkItem {
            // Compté ici et pas à la demande : une rafale d'événements épuiserait les essais d'un coup.
            self.retriesLeft -= 1
            self.giveBackPending()
        }
        scheduledGiveBack = giveBack
        queue.asyncAfter(deadline: .now() + delay, execute: giveBack)
    }

    /// Dans les réglages, pas seulement en mémoire : ils survivent à un arrêt brutal.
    private static var savedRecords: [OutputCutRecord] {
        get {
            UserDefaults.standard.data(forKey: recordsKey)
                .flatMap { try? JSONDecoder().decode([OutputCutRecord].self, from: $0) } ?? []
        }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: recordsKey) }
    }
}
