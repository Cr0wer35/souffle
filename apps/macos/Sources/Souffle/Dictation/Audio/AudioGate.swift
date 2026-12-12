import Foundation
import os

/// Retient l'audio tant que l'appui sur fn n'est pas confirmé comme une dictée, puis le laisse passer.
/// Un tap sur Globe ou fn+Suppr est annulé avant confirmation : son audio n'a jamais quitté le Mac.
/// Appelé depuis le thread audio (`send`) et le thread principal (`open`, `finish`) : protégé par un verrou.
final class AudioGate: Sendable {
    private struct State {
        var isOpen = false
        var pending: [Data] = []
    }

    private let continuation: AsyncStream<Data>.Continuation
    private let state = OSAllocatedUnfairLock(initialState: State())

    init(continuation: AsyncStream<Data>.Continuation) {
        self.continuation = continuation
    }

    func send(_ pcm: Data) {
        // Sous le verrou : un morceau ne peut pas doubler l'audio retenu qu'`open` est en train d'envoyer.
        state.withLock { state in
            if state.isOpen {
                continuation.yield(pcm)
            } else {
                state.pending.append(pcm)
            }
        }
    }

    /// Envoie l'audio retenu, dans l'ordre, puis laisse passer la suite.
    func open() {
        state.withLock { state in
            guard !state.isOpen else { return }
            state.isOpen = true
            state.pending.forEach { continuation.yield($0) }
            state.pending.removeAll()
        }
    }

    func finish() {
        continuation.finish()
    }
}
