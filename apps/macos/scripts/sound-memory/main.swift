import AVFoundation

/// Ce que le convertisseur rend à l'app (`AudioCapture.Chunk`).
enum AudioCapture { struct Chunk { let pcm: Data; let level: Float } }

/// Comme le son du Mac : chaque morceau est dans une mémoire prêtée le temps d'un tour, puis reprise. La relire plante.
func convertsFromLentMemory(rate: Double, frames: Int, turns: Int = 400) -> Bool {
    let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: 2, interleaved: true)!
    let downsampler = PCMDownsampler(inputFormat: format)!
    let size = 1 << 20
    var heard = 0
    for turn in 0..<turns {
        let memory = mmap(nil, size, PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE, -1, 0)!
        let samples = memory.bindMemory(to: Float.self, capacity: frames * 2)
        for index in 0..<frames * 2 { samples[index] = Float(sin(Double(turn * frames + index / 2) * 440 * 2 * .pi / rate)) * 0.5 }
        var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(mNumberChannels: 2, mDataByteSize: UInt32(frames * 8), mData: memory))
        let chunk = withUnsafePointer(to: &list) {
            downsampler.convert(AVAudioPCMBuffer(pcmFormat: format, bufferListNoCopy: $0, deallocator: nil)!)
        }
        heard += (chunk?.pcm.count ?? 0) / 2
        mprotect(memory, size, PROT_NONE)
    }
    let expected = Double(turns * frames) * 16_000 / rate
    print("\(Int(rate)) Hz by \(frames): \(heard) samples of \(Int(expected))")
    return abs(Double(heard) - expected) < 100
}

let cases: [(Double, Int)] = [(48_000, 512), (44_100, 512), (48_000, 4_096), (24_000, 480), (96_000, 512), (16_000, 512)]
let isRight = cases.map { convertsFromLentMemory(rate: $0.0, frames: $0.1) }.allSatisfy { $0 }
print(isRight ? "ok" : "FAILED: sound lost or doubled")
exit(isRight ? 0 : 1)
