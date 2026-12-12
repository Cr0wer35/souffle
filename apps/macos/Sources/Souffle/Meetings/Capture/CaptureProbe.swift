import AppKit
import SouffleCore
import os

/// Modes de développement du Notetaker, lancés par `main.swift` avant l'app (rien d'autre ne démarre) :
/// ils prouvent sur un vrai Mac que le son des deux côtés d'un appel se capture, et ce que la détection voit.
/// Ils écrivent des fichiers pour Mathis, jamais dans les journaux ; ni titre de fenêtre ni URL n'y est écrit.
@MainActor
enum CaptureProbe {
    /// Une seconde capture du micro s'ouvre de 10 à 20 s : deux AVAudioEngine dans un même processus (T4).
    private static let secondMicrophoneWindow = (start: 10, end: 20)
    private static let signalPollInterval: Duration = .seconds(2)

    // MARK: - --probe-meeting-audio <seconds> <dir>

    /// Enregistre `seconds` secondes du micro et du son du Mac dans `mic.wav` et `system.wav`, et leurs mesures dans
    /// `probe.json`. Quitte le processus à la fin.
    static func probeMeetingAudio(seconds: Int, directory: URL) {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            fail("Probe directory: \(error)")
        }
        let microphone = TrackRecorder()
        let system = TrackRecorder()
        let secondMicrophone = TrackRecorder()
        let overlap = OverlapReport()

        let microphoneCapture = AudioCapture()
        do {
            try microphoneCapture.start(onChunk: { microphone.append($0) },
                                        onFailure: { microphone.noteFailure("restartFailed") })
        } catch {
            microphone.noteFailure("startFailed: \(error.localizedDescription)")
        }
        let systemCapture = SystemAudioCapture()
        do {
            try systemCapture.start(onChunk: { system.append($0) }, onFailure: { system.noteFailure(String(describing: $0)) })
        } catch {
            system.noteFailure(String(describing: error))
        }

        let secondCapture = AudioCapture()
        if seconds > secondMicrophoneWindow.end {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(secondMicrophoneWindow.start))
                let before = microphone.chunkCount
                do {
                    try secondCapture.start(onChunk: { secondMicrophone.append($0) },
                                            onFailure: { secondMicrophone.noteFailure("restartFailed") })
                    overlap.started = true
                } catch {
                    secondMicrophone.noteFailure("startFailed: \(error.localizedDescription)")
                }
                try? await Task.sleep(for: .seconds(secondMicrophoneWindow.end - secondMicrophoneWindow.start))
                secondCapture.stop()
                overlap.firstCaptureChunksDuringOverlap = microphone.chunkCount - before
            }
        }

        Task { @MainActor in
            try? await Task.sleep(for: .seconds(seconds))
            microphoneCapture.stop()
            systemCapture.stop()
            let souffleProcessObjectAtEnd = await HALReader(label: "com.cr0wer35.souffle.probe.hal").read(budget: .seconds(2)) {
                () -> Bool? in
                do { return try AudioProcessList.processObject(pid: getpid()) != nil } catch { return nil }
            }
            do {
                try microphone.writeWAV(to: directory.appendingPathComponent("mic.wav"))
                try system.writeWAV(to: directory.appendingPathComponent("system.wav"))
                let report = ProbeReport(
                    macOS: ProcessInfo.processInfo.operatingSystemVersionString,
                    seconds: seconds,
                    souffleProcessObjectAtEnd: souffleProcessObjectAtEnd,
                    microphone: microphone.summary(),
                    system: system.summary(),
                    secondMicrophone: seconds > secondMicrophoneWindow.end
                        ? SecondMicrophoneReport(started: overlap.started, capture: secondMicrophone.summary(),
                                                 firstCaptureChunksDuringOverlap: overlap.firstCaptureChunksDuringOverlap)
                        : nil
                )
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                try encoder.encode(report).write(to: directory.appendingPathComponent("probe.json"))
            } catch {
                fail("Probe write: \(error)")
            }
            // Laisse la file HAL démonter le tap et l'appareil agrégé avant de quitter.
            try? await Task.sleep(for: .seconds(1))
            exit(0)
        }
    }

    // MARK: - --print-call-signals <seconds> <file>

    /// Toutes les 2 s pendant `seconds` secondes, écrit dans `file` le verdict de `CallDetector` et l'usage du micro
    /// par app d'appel ou navigateur connu, avec le nombre de titres lus et la présence d'une URL, jamais leur texte.
    /// Quitte le processus à la fin.
    static func printCallSignals(seconds: Int, file: URL) {
        Task { @MainActor in
            var lines = ["accessibility=\(AXIsProcessTrusted() ? "granted" : "not granted") macOS=\(ProcessInfo.processInfo.operatingSystemVersionString)"]
            let start = ContinuousClock.now
            while ContinuousClock.now - start < .seconds(seconds) {
                let elapsed = (ContinuousClock.now - start).components.seconds
                let signals = await CallSignalReader.signals()
                lines.append("t=\(elapsed)s " + describe(signals))
                try? await Task.sleep(for: signalPollInterval)
            }
            do {
                try (lines.joined(separator: "\n") + "\n").write(to: file, atomically: true, encoding: .utf8)
            } catch {
                fail("Signals write: \(error)")
            }
            exit(0)
        }
    }

    private static func describe(_ signals: [CallSignal]) -> String {
        let verdict = CallDetector.detect(signals).map { "\($0.platform.rawValue)/\($0.via) app=\($0.appBundleID)" } ?? "none"
        let apps = signals.filter { isKnownCallApp($0.bundleID) || $0.bundleID.hasPrefix("com.apple.webkit") }.map { signal in
            "\(signal.bundleID) mic=\(signal.usesMicrophone ? "on" : "off") titles=\(signal.windowTitles.count) url=\(signal.url == nil ? "no" : "yes")"
        }
        return (["verdict=\(verdict)"] + apps).joined(separator: " | ")
    }

    /// Une app d'appel ou un navigateur que `CallDetector` reconnaîtrait pendant un appel Meet. Dérivé de
    /// `CallDetector` lui-même pour ne pas recopier ses listes.
    private static func isKnownCallApp(_ bundleID: String) -> Bool {
        CallDetector.detect([CallSignal(bundleID: bundleID, usesMicrophone: true, url: "https://meet.google.com/abc-defg-hij")]) != nil
    }

    private static func fail(_ message: String) -> Never {
        FileHandle.standardError.write(Data((message + "\n").utf8))
        exit(1)
    }
}

// MARK: - Mesures

@MainActor
private final class OverlapReport {
    var started = false
    var firstCaptureChunksDuringOverlap: Int?
}

private struct ProbeReport: Encodable {
    let macOS: String
    let seconds: Int
    /// Souffle avait un objet processus dans le HAL à la fin de la mesure. `nil` : HAL sans réponse. Au montage du
    /// tap, la réponse est dans le journal (« Souffle excluded: true »).
    let souffleProcessObjectAtEnd: Bool?
    let microphone: TrackSummary
    let system: TrackSummary
    let secondMicrophone: SecondMicrophoneReport?
}

private struct SecondMicrophoneReport: Encodable {
    let started: Bool
    let capture: TrackSummary
    /// Morceaux reçus par la première capture pendant que la seconde tournait : 0 si elle a été coupée.
    let firstCaptureChunksDuringOverlap: Int?
}

private struct TrackSummary: Encodable {
    let chunks: Int
    let seconds: Double
    /// Part des morceaux faits de zéros exacts : proche de 100 % quand la capture est refusée (T2).
    let zeroChunkShare: Double
    let meanLevel: Double
    let peakLevel: Double
    /// Échecs signalés, avec leur OSStatus le cas échéant (`tapCreationFailed(-50)`).
    let failures: [String]
}

/// Accumule les morceaux d'une capture, depuis la file audio.
private final class TrackRecorder: @unchecked Sendable {
    private struct State {
        var pcm = Data()
        var chunks = 0
        var zeroChunks = 0
        var levelSum = 0.0
        var peakLevel = 0.0
        var failures: [String] = []
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    var chunkCount: Int { state.withLock(\.chunks) }

    func append(_ chunk: AudioCapture.Chunk) {
        state.withLock { state in
            state.pcm.append(chunk.pcm)
            state.chunks += 1
            if chunk.isExactlySilent { state.zeroChunks += 1 }
            state.levelSum += Double(chunk.level)
            state.peakLevel = max(state.peakLevel, Double(chunk.level))
        }
    }

    func noteFailure(_ failure: String) {
        state.withLock { $0.failures.append(failure) }
    }

    func summary() -> TrackSummary {
        state.withLock { state in
            TrackSummary(
                chunks: state.chunks,
                seconds: Double(state.pcm.count / MemoryLayout<Int16>.size) / PCMDownsampler.outputFormat.sampleRate,
                zeroChunkShare: state.chunks == 0 ? 0 : Double(state.zeroChunks) / Double(state.chunks),
                meanLevel: state.chunks == 0 ? 0 : state.levelSum / Double(state.chunks),
                peakLevel: state.peakLevel,
                failures: state.failures
            )
        }
    }

    /// WAV PCM 16 bits mono, au format de sortie de `PCMDownsampler`.
    func writeWAV(to url: URL) throws {
        let pcm = state.withLock(\.pcm)
        let sampleRate = UInt32(PCMDownsampler.outputFormat.sampleRate)
        var header = Data()
        func append<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { header.append(contentsOf: $0) } }
        header.append(contentsOf: Array("RIFF".utf8))
        append(UInt32(36 + pcm.count))
        header.append(contentsOf: Array("WAVEfmt ".utf8))
        append(UInt32(16))           // taille du bloc fmt
        append(UInt16(1))            // PCM
        append(UInt16(1))            // mono
        append(sampleRate)
        append(sampleRate * 2)       // octets par seconde
        append(UInt16(2))            // octets par trame
        append(UInt16(16))           // bits par échantillon
        header.append(contentsOf: Array("data".utf8))
        append(UInt32(pcm.count))
        try (header + pcm).write(to: url)
    }
}
