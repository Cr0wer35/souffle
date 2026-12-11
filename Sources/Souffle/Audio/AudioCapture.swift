import AVFoundation

/// Capture le micro et le convertit en PCM 16 kHz mono 16 bits, prêt pour le streaming.
/// Les rappels arrivent sur le thread audio.
final class AudioCapture: @unchecked Sendable {
    struct Chunk: Sendable {
        let pcm: Data
        /// Niveau RMS normalisé entre 0 et 1.
        let level: Float
    }

    private let engine = AVAudioEngine()
    private let outputFormat = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: true)!
    private var converter: AVAudioConverter?

    func start(onChunk: @escaping @Sendable (Chunk) -> Void) throws {
        let input = engine.inputNode
        let inputFormat = input.outputFormat(forBus: 0)
        guard let converter = AVAudioConverter(from: inputFormat, to: outputFormat) else {
            throw AudioCaptureError.unsupportedInputFormat
        }
        self.converter = converter

        input.installTap(onBus: 0, bufferSize: 2048, format: inputFormat) { [weak self] buffer, _ in
            guard let self, let chunk = self.convert(buffer) else { return }
            onChunk(chunk)
        }
        engine.prepare()
        try engine.start()
    }

    func stop() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        converter = nil
    }

    private func convert(_ buffer: AVAudioPCMBuffer) -> Chunk? {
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
        return Chunk(pcm: data, level: Self.rms(samples, count: count))
    }

    private static func rms(_ samples: UnsafePointer<Int16>, count: Int) -> Float {
        var sum: Float = 0
        for index in 0..<count {
            let value = Float(samples[index]) / Float(Int16.max)
            sum += value * value
        }
        return min(1, (sum / Float(max(count, 1))).squareRoot() * 4)
    }
}

enum AudioCaptureError: LocalizedError {
    case unsupportedInputFormat

    var errorDescription: String? {
        "Format du micro non pris en charge."
    }
}
