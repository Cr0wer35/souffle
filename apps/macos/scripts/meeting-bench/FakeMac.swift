import Foundation
import SouffleCore
import os

/// Le micro et le son du Mac du banc : chaque demi-seconde de son est un mot numéroté, positif au micro, négatif dans
/// le son du Mac. Garde ce qui a été capté, et quand.
final class FakeMac: @unchecked Sendable {
    static let shared = FakeMac()
    static let chunkMs = 100
    static let chunksPerWord = 5
    /// Deux personnes se parlent, dix secondes chacune.
    static let wordsPerVoice = 20

    struct Heard: Codable { let word: Int; let source: TranscriptSource; let uptime: Double }

    private let lock = NSLock()
    private let queue = DispatchQueue(label: "bench.mac", qos: .userInteractive)
    private var timer: DispatchSourceTimer?
    private var began = ProcessInfo.processInfo.systemUptime
    private var ticks = 0
    private var listeners: [ObjectIdentifier: (source: TranscriptSource, deliver: @Sendable (AudioCapture.Chunk) -> Void)] = [:]
    private var unplugged: Set<TranscriptSource> = []
    private var silent: Set<TranscriptSource> = []
    private var heardChunks: [Heard] = []

    var heard: [Heard] { lock.withLock { heardChunks } }

    func run() {
        began = ProcessInfo.processInfo.systemUptime
        let timer = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
        timer.schedule(deadline: .now(), repeating: .milliseconds(20), leeway: .milliseconds(2))
        timer.setEventHandler { [self] in tick() }
        timer.resume()
        self.timer = timer
    }

    func listen(_ owner: AnyObject, _ source: TranscriptSource, _ deliver: @escaping @Sendable (AudioCapture.Chunk) -> Void) {
        lock.withLock { listeners[ObjectIdentifier(owner)] = (source, deliver) }
    }

    func leave(_ owner: AnyObject) { lock.withLock { _ = listeners.removeValue(forKey: ObjectIdentifier(owner)) } }

    /// Un appareil qui change : plus aucun son de ces sources pendant ce temps.
    func unplug(_ sources: Set<TranscriptSource>, for seconds: Double) async {
        lock.withLock { unplugged = sources }
        try? await Task.sleep(for: .seconds(seconds))
        lock.withLock { unplugged = [] }
    }

    /// Capot fermé : plus rien n'est capté, les connexions meurent, et l'horloge de la réunion a avancé au réveil.
    func sleep(for seconds: Double) async {
        async let network: Void = FakeScribe.shared.freeze(for: 1)
        async let capture: Void = unplug([.microphone, .system], for: 1.5)
        RecordingClock.slept.withLock { $0 += seconds }
        _ = await (network, capture)
    }

    /// Quelqu'un qui écoute : le son arrive, personne n'y parle.
    func silence(_ sources: Set<TranscriptSource>) { lock.withLock { silent = sources } }

    private func tick() {
        let now = ProcessInfo.processInfo.systemUptime
        while Double(ticks + 1) * Double(Self.chunkMs) / 1000 <= now - began {
            let word = ticks / Self.chunksPerWord + 1
            ticks += 1
            let targets = lock.withLock {
                listeners.values.filter { !unplugged.contains($0.source) }.map { target in
                    let said = silent.contains(target.source) ? 0 : word
                    if said > 0 { heardChunks.append(Heard(word: said, source: target.source, uptime: RecordingClock.now - Double(Self.chunkMs) / 1000)) }
                    return (source: target.source, deliver: target.deliver, word: said)
                }
            }
            for target in targets {
                let sample = Int16(target.source == .microphone ? target.word : -target.word)
                let pcm = [Int16](repeating: sample, count: 16 * Self.chunkMs).withUnsafeBytes { Data($0) }
                target.deliver(AudioCapture.Chunk(pcm: pcm))
            }
        }
    }
}

// Les mêmes noms et les mêmes fonctions que les captures de l'app, qu'elles remplacent dans le banc.

final class AudioCapture: @unchecked Sendable {
    struct Chunk: Sendable {
        let pcm: Data
        var isExactlySilent: Bool { pcm.allSatisfy { $0 == 0 } }
    }

    func start(onChunk: @escaping @Sendable (Chunk) -> Void, onFailure: @escaping @Sendable () -> Void) throws {
        FakeMac.shared.listen(self, .microphone, onChunk)
    }

    func stop() { FakeMac.shared.leave(self) }
}

enum SystemAudioFailure: Error, Equatable, Sendable {
    case unavailableOnThisMacOS, tapCreationFailed(OSStatus), deviceLost, silentWhileAudioPlays
}

final class SystemAudioCapture: @unchecked Sendable {
    func start(onChunk: @escaping @Sendable (AudioCapture.Chunk) -> Void,
               onFailure: @escaping @Sendable (SystemAudioFailure) -> Void) throws {
        FakeMac.shared.listen(self, .system, onChunk)
    }

    func stop() { FakeMac.shared.leave(self) }
}

enum RecordingClock {
    static let slept = OSAllocatedUnfairLock(initialState: 0.0)
    static var now: Double { ProcessInfo.processInfo.systemUptime + slept.withLock { $0 } }
}

/// Rien n'est lu ni écrit dans les réglages de Souffle.
enum Preferences {
    nonisolated(unsafe) static var systemAudioAccess = SystemAudioAccess.notAsked
}
