import SouffleCore
import Testing

@Suite("WaitForAll")
struct WaitForAllTests {
    /// Une lecture qui ne finit qu'une fois annulée, comme celle d'une transcription dont le serveur ne répond plus.
    /// La limite de 3 s évite de bloquer la suite si l'annulation n'arrive pas.
    private func stuckReader() -> Task<Void, Never> {
        Task { try? await Task.sleep(for: .seconds(3)) }
    }

    @Test("A task that never ends is cancelled at the budget, and does not hold the wait")
    func stuck() async {
        let reader = stuckReader()
        let elapsed = await ContinuousClock().measure { await waitForAll([reader], budget: .milliseconds(50)) }
        #expect(elapsed < .seconds(2))
        #expect(reader.isCancelled)
    }

    @Test("Tasks already done are not waited for until the budget")
    func done() async {
        let elapsed = await ContinuousClock().measure { await waitForAll([Task {}], budget: .seconds(3)) }
        #expect(elapsed < .seconds(2))
    }
}
