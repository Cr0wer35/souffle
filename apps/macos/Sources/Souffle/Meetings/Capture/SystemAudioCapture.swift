import AVFoundation
import CoreAudio
import SouffleCore
import os

/// Pourquoi la capture du son du Mac s'est arrêtée ou n'a pas pu démarrer.
enum SystemAudioFailure: Error, Equatable, Sendable {
    /// Avant macOS 14.4 : le Notetaker n'est pas proposé.
    case unavailableOnThisMacOS
    /// Le tap, l'appareil agrégé ou sa lecture n'ont pas pu être créés (ou le HAL n'a pas répondu dans le budget).
    case tapCreationFailed(OSStatus)
    /// La sortie audio a changé et la capture n'a pas pu être remontée dessus.
    case deviceLost
    /// Que des zéros alors qu'une app joue du son : la permission est probablement refusée (T2). Seul échec qui
    /// n'arrête pas la capture : l'appelant décide.
    case silentWhileAudioPlays
}

/// Capture tout le son du Mac, sauf celui de Souffle, et le convertit en PCM 16 kHz mono 16 bits.
///
/// Un tap de processus global (excluant Souffle) est lu à travers un appareil agrégé privé posé sur la sortie
/// par défaut, par un IOProc, à l'écart d'AVAudioEngine. Tous les appels au HAL passent par une file dédiée,
/// jamais le thread principal, dans un budget de 2 s (T11). Si la sortie par défaut change (AirPods), le tap et
/// l'appareil sont remontés sur la nouvelle (T10). Les morceaux arrivent sur une file audio dédiée.
final class SystemAudioCapture: @unchecked Sendable {
    private static let halBudget: DispatchTimeInterval = .seconds(2)
    /// Fréquence de lecture des processus qui jouent du son, pour le détecteur de capture muette.
    private static let playbackPollInterval: DispatchTimeInterval = .seconds(1)

    private struct Callbacks {
        let onChunk: @Sendable (AudioCapture.Chunk) -> Void
        let onFailure: @Sendable (SystemAudioFailure) -> Void
    }

    private let halQueue = DispatchQueue(label: "com.cr0wer35.souffle.system-audio.hal")
    private let ioQueue = DispatchQueue(label: "com.cr0wer35.souffle.system-audio.io", qos: .userInteractive)
    private let callbacks = OSAllocatedUnfairLock<Callbacks?>(initialState: nil)
    private let silence = OSAllocatedUnfairLock(initialState: SilenceState())

    // File HAL seulement.
    private var device: TapDevice?
    private var outputListener: AudioObjectPropertyListenerBlock?
    private var playbackTimer: DispatchSourceTimer?

    /// Ne lève que `.unavailableOnThisMacOS`. Le montage se fait ensuite hors du thread appelant : ses échecs
    /// arrivent par `onFailure`, sur une file quelconque, et arrêtent la capture.
    func start(onChunk: @escaping @Sendable (AudioCapture.Chunk) -> Void,
               onFailure: @escaping @Sendable (SystemAudioFailure) -> Void) throws {
        guard #available(macOS 14.4, *) else { throw SystemAudioFailure.unavailableOnThisMacOS }
        callbacks.withLock { $0 = Callbacks(onChunk: onChunk, onFailure: onFailure) }
        silence.withLock { $0 = SilenceState() }
        halQueue.async { [self] in
            guard mount(failure: { .tapCreationFailed($0) }) else { return }
            listenForOutputChanges()
            startPlaybackPolling()
        }
    }

    /// Plus aucun morceau ni échec après l'appel ; le démontage se fait sur la file HAL.
    func stop() {
        callbacks.withLock { $0 = nil }
        halQueue.async { [self] in release() }
    }

    /// Démonte tout : tap, appareil agrégé, écoute de la sortie, lecture des processus.
    private func release() {
        playbackTimer?.cancel()
        playbackTimer = nil
        if let outputListener {
            var address = HALProperty.address(kAudioHardwarePropertyDefaultOutputDevice)
            AudioObjectRemovePropertyListenerBlock(HALProperty.systemObject, &address, halQueue, outputListener)
        }
        outputListener = nil
        device?.tearDown()
        device = nil
    }

    // MARK: - Montage (file HAL)

    /// Monte le tap et l'appareil agrégé ; vrai si la capture tourne. Si le HAL ne répond pas dans le budget,
    /// l'échec est signalé tout de suite et un montage qui aboutit trop tard se démonte seul.
    private func mount(failure: @escaping @Sendable (OSStatus) -> SystemAudioFailure) -> Bool {
        guard #available(macOS 14.4, *) else { return false }
        device?.tearDown()
        device = nil

        let attempt = OSAllocatedUnfairLock(initialState: MountAttempt.pending)
        DispatchQueue.global().asyncAfter(deadline: .now() + Self.halBudget) { [weak self] in
            guard attempt.withLock({ $0.abandonIfPending() }) else { return }
            Log.audio.error("System audio: HAL over budget")
            self?.fail(failure(kAudioHardwareUnspecifiedError))
        }

        let result: Result<TapDevice, HALError>
        do {
            result = .success(try TapDevice.make(queue: ioQueue) { [weak self] chunk in
                self?.deliver(chunk)
            })
        } catch {
            result = .failure(error)
        }

        let inTime = attempt.withLock { $0.finishIfPending() }
        let stillWanted = callbacks.withLock { $0 != nil }
        switch result {
        case .success(let mounted) where inTime && stillWanted:
            device = mounted
            Log.audio.notice("System audio: capture running, Souffle excluded: \(mounted.excludesSouffle, privacy: .public)")
            return true
        case .success(let late):
            late.tearDown()
            return false
        case .failure(let error):
            Log.audio.error("System audio: mount failed, status \(error.status, privacy: .public)")
            if inTime { fail(failure(error.status)) }
            return false
        }
    }

    private func listenForOutputChanges() {
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            guard let self, self.callbacks.withLock({ $0 != nil }) else { return }
            Log.audio.notice("System audio: default output changed, remounting")
            _ = self.mount(failure: { _ in .deviceLost })
        }
        var address = HALProperty.address(kAudioHardwarePropertyDefaultOutputDevice)
        let status = AudioObjectAddPropertyListenerBlock(HALProperty.systemObject, &address, halQueue, listener)
        if status == noErr {
            outputListener = listener
        } else {
            Log.audio.error("System audio: output listener failed, status \(status, privacy: .public)")
        }
    }

    // MARK: - Capture muette (T2)

    /// Lit chaque seconde si une autre app que Souffle joue du son : sans elle, des zéros sont un vrai silence.
    private func startPlaybackPolling() {
        let timer = DispatchSource.makeTimerSource(queue: halQueue)
        timer.schedule(deadline: .now(), repeating: Self.playbackPollInterval)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            let ownPID = getpid()
            let othersPlaying = ((try? AudioProcessList.read()) ?? []).contains { $0.isRunningOutput && $0.pid != ownPID }
            self.silence.withLock { $0.othersPlaying = othersPlaying }
        }
        timer.resume()
        playbackTimer = timer
    }

    // MARK: - Livraison (file audio)

    private func deliver(_ chunk: AudioCapture.Chunk) {
        guard let callbacks = callbacks.withLock({ $0 }) else { return }
        callbacks.onChunk(chunk)
        let now = ProcessInfo.processInfo.systemUptime
        let silent = silence.withLock { state in
            state.detector.observe(chunkIsSilent: chunk.isExactlySilent, othersPlaying: state.othersPlaying, at: now)
        }
        if silent {
            Log.audio.error("System audio: only zeros while audio plays")
            callbacks.onFailure(.silentWhileAudioPlays)
        }
    }

    /// Un échec de montage est définitif : l'appelant est prévenu une fois et la capture ne revient pas seule
    /// (au prochain changement de sortie, par exemple). Depuis n'importe quelle file.
    private func fail(_ failure: SystemAudioFailure) {
        let callbacks = callbacks.withLock { callbacks in
            defer { callbacks = nil }
            return callbacks
        }
        guard let callbacks else { return }
        callbacks.onFailure(failure)
        halQueue.async { [self] in release() }
    }
}

private struct SilenceState {
    var detector = SilentCaptureDetector()
    var othersPlaying = false
}

/// Un montage en cours : il aboutit dans le budget, ou il est abandonné et se démontera seul.
private enum MountAttempt {
    case pending, finished, abandoned

    mutating func abandonIfPending() -> Bool {
        guard self == .pending else { return false }
        self = .abandoned
        return true
    }

    mutating func finishIfPending() -> Bool {
        guard self == .pending else { return false }
        self = .finished
        return true
    }
}

extension AudioCapture.Chunk {
    /// Que des échantillons nuls : ce que livre un tap refusé, à la différence d'un silence réel (T2).
    var isExactlySilent: Bool { pcm.allSatisfy { $0 == 0 } }
}

/// Un tap global excluant Souffle, l'appareil agrégé privé qui le porte, et la lecture (IOProc) qui le vide.
private final class TapDevice {
    /// Faux si Souffle n'avait pas encore d'objet processus dans le HAL : son propre son serait alors capté.
    let excludesSouffle: Bool
    private let tapID: AudioObjectID
    private let aggregateID: AudioObjectID
    private let ioProcID: AudioDeviceIOProcID

    private init(excludesSouffle: Bool, tapID: AudioObjectID, aggregateID: AudioObjectID, ioProcID: AudioDeviceIOProcID) {
        self.excludesSouffle = excludesSouffle
        self.tapID = tapID
        self.aggregateID = aggregateID
        self.ioProcID = ioProcID
    }

    /// Chaque étape réussie est défaite si une suivante échoue.
    @available(macOS 14.4, *)
    static func make(queue: DispatchQueue,
                     onChunk: @escaping (AudioCapture.Chunk) -> Void) throws(HALError) -> TapDevice {
        let outputID = try HALProperty.value(HALProperty.systemObject, kAudioHardwarePropertyDefaultOutputDevice,
                                             initial: AudioObjectID(kAudioObjectUnknown))
        guard let outputUID = try HALProperty.string(outputID, kAudioDevicePropertyDeviceUID) else {
            throw HALError(status: kAudioHardwareBadDeviceError)
        }
        // Lu après un premier échange avec le HAL : l'objet processus de Souffle existe alors plus sûrement.
        let souffle = try AudioProcessList.processObject(pid: getpid())

        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: souffle.map { [$0] } ?? [])
        description.name = "Souffle"
        description.uuid = UUID()
        description.isPrivate = true
        description.muteBehavior = .unmuted
        var tapID = AudioObjectID(kAudioObjectUnknown)
        try check(AudioHardwareCreateProcessTap(description, &tapID))

        do throws(HALError) {
            var streamDescription = try HALProperty.value(tapID, kAudioTapPropertyFormat, initial: AudioStreamBasicDescription())
            guard let format = AVAudioFormat(streamDescription: &streamDescription),
                  let downsampler = PCMDownsampler(inputFormat: format) else {
                throw HALError(status: kAudioHardwareUnsupportedOperationError)
            }

            let aggregate: [String: Any] = [
                kAudioAggregateDeviceNameKey: "Souffle",
                kAudioAggregateDeviceUIDKey: UUID().uuidString,
                kAudioAggregateDeviceMainSubDeviceKey: outputUID,
                kAudioAggregateDeviceIsPrivateKey: true,
                kAudioAggregateDeviceIsStackedKey: false,
                kAudioAggregateDeviceTapAutoStartKey: true,
                kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
                kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true,
                                                   kAudioSubTapUIDKey: description.uuid.uuidString]],
            ]
            var aggregateID = AudioObjectID(kAudioObjectUnknown)
            try check(AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &aggregateID))

            do throws(HALError) {
                // La file est série : le convertisseur n'est jamais utilisé par deux tampons à la fois.
                Log.audio.notice("System audio: tap format \(format.sampleRate, privacy: .public) Hz, \(format.channelCount, privacy: .public) ch, interleaved \(format.isInterleaved, privacy: .public)")
                var layoutLogged = false
                var procID: AudioDeviceIOProcID?
                try check(AudioDeviceCreateIOProcIDWithBlock(&procID, aggregateID, queue) { _, input, _, _, _ in
                    if !layoutLogged {
                        // Une sortie qui a aussi un micro (AirPods) pourrait ajouter ses tampons à ceux du tap : à
                        // vérifier par le probe.
                        layoutLogged = true
                        Log.audio.notice("System audio: first input has \(input.pointee.mNumberBuffers, privacy: .public) buffers")
                    }
                    guard let buffer = AVAudioPCMBuffer(pcmFormat: format, bufferListNoCopy: input, deallocator: nil),
                          let chunk = downsampler.convert(buffer) else { return }
                    onChunk(chunk)
                })
                guard let procID else { throw HALError(status: kAudioHardwareUnspecifiedError) }
                do throws(HALError) {
                    try check(AudioDeviceStart(aggregateID, procID))
                } catch {
                    AudioDeviceDestroyIOProcID(aggregateID, procID)
                    throw error
                }
                return TapDevice(excludesSouffle: souffle != nil, tapID: tapID, aggregateID: aggregateID, ioProcID: procID)
            } catch {
                AudioHardwareDestroyAggregateDevice(aggregateID)
                throw error
            }
        } catch {
            AudioHardwareDestroyProcessTap(tapID)
            throw error
        }
    }

    func tearDown() {
        AudioDeviceStop(aggregateID, ioProcID)
        AudioDeviceDestroyIOProcID(aggregateID, ioProcID)
        AudioHardwareDestroyAggregateDevice(aggregateID)
        // Toujours vrai : un TapDevice n'existe que monté par `make`, réservé à macOS 14.4.
        if #available(macOS 14.4, *) { AudioHardwareDestroyProcessTap(tapID) }
    }

    private static func check(_ status: OSStatus) throws(HALError) {
        guard status == noErr else { throw HALError(status: status) }
    }
}
