import Foundation
import Testing
@testable import SouffleCore

@Suite("ReplayBuffer")
struct ReplayBufferTests {
    /// `ms` millisecondes d'audio, marquées d'un octet pour les reconnaître.
    private func audio(_ ms: Int, mark: UInt8) -> Data {
        Data(repeating: mark, count: ms * ReplayBuffer.bytesPerMillisecond)
    }

    @Test func positionCountsEverythingReceived() {
        var buffer = ReplayBuffer(capacityMs: 1_000)
        for _ in 0..<30 { buffer.append(audio(100, mark: 1)) }
        #expect(buffer.endMs == 3_000)
    }

    @Test func keepsTheLastWindowAndItsStart() {
        var buffer = ReplayBuffer(capacityMs: 1_000)
        for index in 0..<30 { buffer.append(audio(100, mark: UInt8(index))) }
        let retained = buffer.retained
        #expect(retained.startMs == 2_000)
        #expect(retained.pcm.count == 1_000 * ReplayBuffer.bytesPerMillisecond)
        #expect(retained.pcm.first == 20)
        #expect(retained.pcm.last == 29)
    }

    @Test func shortStreamIsKeptWhole() {
        var buffer = ReplayBuffer(capacityMs: 10_000)
        buffer.append(audio(300, mark: 7))
        #expect(buffer.retained.startMs == 0)
        #expect(buffer.retained.pcm.count == 300 * ReplayBuffer.bytesPerMillisecond)
    }

    @Test func aChunkLongerThanTheWindowIsNeverDropped() {
        var buffer = ReplayBuffer(capacityMs: 100)
        buffer.append(audio(50, mark: 1))
        buffer.append(audio(500, mark: 2))
        #expect(buffer.retained.startMs == 50)
        #expect(buffer.retained.pcm.allSatisfy { $0 == 2 })
    }
}
