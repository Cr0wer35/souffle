import AVFoundation

/// Ce que le faux ElevenLabs du banc des réunions demande au faux Mac, absent d'ici.
enum FakeMac {
    static let wordsPerVoice = 6
}

enum Sound {
    /// Les échantillons d'un fichier déjà en 16 kHz mono 16 bits (`prepare.py`).
    static func pcm(_ url: URL) throws -> Data {
        let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatInt16, interleaved: true)
        precondition(file.fileFormat.sampleRate == 16_000 && file.fileFormat.channelCount == 1)
        let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
        try file.read(into: buffer)
        return Data(bytes: buffer.int16ChannelData![0], count: Int(buffer.frameLength) * 2)
    }
}
