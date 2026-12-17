import AVFoundation
import SouffleCore

/// Convertit des tampons PCM d'un format d'entrée quelconque (micro, son du Mac) en PCM 16 kHz mono 16 bits,
/// prêt pour le streaming, avec leur niveau perçu.
///
/// Pas thread-safe : le propriétaire le protège (le micro le remplace à chaque changement de périphérique).
final class PCMDownsampler {
    static let outputFormat = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: true)!

    private let converter: AVAudioConverter
    /// Le dernier morceau donné au convertisseur, dans une mémoire à nous : il en garde un reste pour l’appel suivant. Celle
    /// du HAL peut être reprise entre-temps (un micro qui s’ouvre) : Souffle a planté ainsi (2026-12-17).
    private var input: AVAudioPCMBuffer?

    /// `nil` si AVAudioConverter ne sait pas convertir ce format.
    init?(inputFormat: AVAudioFormat) {
        guard let converter = AVAudioConverter(from: inputFormat, to: Self.outputFormat) else { return nil }
        self.converter = converter
    }

    func convert(_ buffer: AVAudioPCMBuffer) -> AudioCapture.Chunk? {
        guard let input = Self.copy(of: buffer) else { return nil }
        // Le précédent vit jusqu’à la fin de cette conversion, qui commence par en lire le reste.
        let previous = self.input
        defer { withExtendedLifetime(previous) {} }
        self.input = input

        let ratio = Self.outputFormat.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 1
        guard let output = AVAudioPCMBuffer(pcmFormat: Self.outputFormat, frameCapacity: capacity) else { return nil }

        var consumed = false
        var error: NSError?
        converter.convert(to: output, error: &error) { _, status in
            if consumed {
                status.pointee = .noDataNow
                return nil
            }
            consumed = true
            status.pointee = .haveData
            return input
        }
        guard error == nil, output.frameLength > 0, let samples = output.int16ChannelData?[0] else { return nil }

        let count = Int(output.frameLength)
        let data = Data(bytes: samples, count: count * MemoryLayout<Int16>.size)
        return AudioCapture.Chunk(pcm: data, level: AudioLevel.perceptual(rms: Self.rms(samples, count: count)))
    }

    private static func copy(of buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let copy = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: buffer.frameLength) else { return nil }
        copy.frameLength = buffer.frameLength
        let from = UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList)
        let to = UnsafeMutableAudioBufferListPointer(copy.mutableAudioBufferList)
        for (source, target) in zip(from, to) {
            guard let start = source.mData, let end = target.mData else { return nil }
            memcpy(end, start, Int(min(source.mDataByteSize, target.mDataByteSize)))
        }
        return copy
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
