import AVFoundation
import SouffleCore
import os

/// Capture le micro et le convertit en PCM 16 kHz mono 16 bits, prêt pour le streaming.
///
/// Les morceaux arrivent sur le thread audio. Si le micro change pendant la capture (AirPods branchés,
/// micro externe débranché), AVAudioEngine s'arrête et poste `AVAudioEngineConfigurationChange` :
/// la capture est relancée avec le format du nouveau micro, sans interrompre la dictée.
final class AudioCapture: @unchecked Sendable {
    struct Chunk: Sendable {
        let pcm: Data
        /// Niveau perçu, entre 0 (silence) et 1 (voix forte).
        let level: Float
    }

    /// ~21 ms par morceau à 48 kHz : l'onde suit la voix sans retard visible.
    private static let bufferSize: AVAudioFrameCount = 1024
    /// Un micro qui se connecte (AirPods) annonce souvent un format vide pendant quelques centaines de ms.
    private static let restartAttempts = 3
    private static let restartDelay: Duration = .milliseconds(300)

    private let engine = AVAudioEngine()
    private let outputFormat = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: true)!
    /// Lu sur le thread audio, remplacé au changement de micro : protégé par un verrou.
    private let converter = OSAllocatedUnfairLock<AVAudioConverter?>(uncheckedState: nil)
    private var onChunk: (@Sendable (Chunk) -> Void)?
    private var onFailure: (@Sendable () -> Void)?
    private var configurationObserver: NSObjectProtocol?
    private var restartTask: Task<Void, Never>?

    /// `onFailure` : le micro a changé et n'a pas pu être relancé après plusieurs tentatives.
    func start(onChunk: @escaping @Sendable (Chunk) -> Void, onFailure: @escaping @Sendable () -> Void) throws {
        self.onChunk = onChunk
        self.onFailure = onFailure
        try startEngine()
        configurationObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            self?.restartAfterConfigurationChange()
        }
    }

    func stop() {
        restartTask?.cancel()
        if let configurationObserver { NotificationCenter.default.removeObserver(configurationObserver) }
        configurationObserver = nil
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        converter.withLockUnchecked { $0 = nil }
        onChunk = nil
        onFailure = nil
    }

    private func startEngine() throws {
        let input = engine.inputNode
        // Une tentative précédente a pu poser la capture puis échouer au démarrage : AVFoundation lève
        // une exception si on en pose une seconde sur le même bus.
        input.removeTap(onBus: 0)
        let inputFormat = input.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0, let newConverter = AVAudioConverter(from: inputFormat, to: outputFormat) else {
            throw AudioCaptureError.unsupportedInputFormat
        }
        converter.withLockUnchecked { $0 = newConverter }
        input.installTap(onBus: 0, bufferSize: Self.bufferSize, format: inputFormat) { [weak self] buffer, _ in
            guard let self, let chunk = self.convert(buffer) else { return }
            self.onChunk?(chunk)
        }
        engine.prepare()
        try engine.start()
    }

    private func restartAfterConfigurationChange() {
        guard onChunk != nil else { return }
        Log.audio.notice("Audio configuration changed: restarting capture")
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        restartTask?.cancel() // deux notifications rapprochées : une seule relance
        restartTask = Task { @MainActor [weak self] in
            for attempt in 1...Self.restartAttempts {
                guard let self, self.onChunk != nil, !Task.isCancelled else { return } // arrêtée ou remplacée
                do {
                    try self.startEngine()
                    return
                } catch {
                    Log.audio.error("Capture restart \(attempt, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
                    try? await Task.sleep(for: Self.restartDelay)
                }
            }
            guard let self, !Task.isCancelled, self.onChunk != nil else { return } // remplacée ou arrêtée
            self.onFailure?()
        }
    }

    private func convert(_ buffer: AVAudioPCMBuffer) -> Chunk? {
        converter.withLockUnchecked { converter -> Chunk? in
            guard let converter else { return nil }
            let ratio = outputFormat.sampleRate / buffer.format.sampleRate
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 1
            guard let output = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: capacity) else { return nil }

            var consumed = false
            var error: NSError?
            converter.convert(to: output, error: &error) { _, status in
                if consumed {
                    status.pointee = .noDataNow
                    return nil
                }
                consumed = true
                status.pointee = .haveData
                return buffer
            }
            guard error == nil, output.frameLength > 0, let samples = output.int16ChannelData?[0] else { return nil }

            let count = Int(output.frameLength)
            let data = Data(bytes: samples, count: count * MemoryLayout<Int16>.size)
            return Chunk(pcm: data, level: AudioLevel.perceptual(rms: Self.rms(samples, count: count)))
        }
    }

    private static func rms(_ samples: UnsafePointer<Int16>, count: Int) -> Float {
        var sum: Float = 0
        for index in 0..<count {
            let value = Float(samples[index]) / Float(Int16.max)
            sum += value * value
        }
        return (sum / Float(max(count, 1))).squareRoot()
    }
}

enum AudioCaptureError: LocalizedError {
    case unsupportedInputFormat

    var errorDescription: String? {
        "Format du micro non pris en charge."
    }
}
