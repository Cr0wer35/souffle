import SouffleCore
import Testing

/// Sans horloge : une machine chargée (celle de la CI) peut rester dix secondes sans rien faire avancer. Une attente
/// qui ne finit pas quand elle doit passe la limite de la suite, qui la dit.
@Suite("WaitForAll", .timeLimit(.minutes(1)))
struct WaitForAllTests {
    @Test("A task that never ends is cancelled at the budget, and does not hold the wait")
    func stuck() async {
        // Une lecture qui ne finit qu'une fois annulée, comme celle d'une transcription dont le serveur ne répond plus.
        let reader = Task<Void, Never> { try? await Task.sleep(for: .seconds(90)) }
        await waitForAll([reader], budget: .milliseconds(50))
        #expect(reader.isCancelled)
    }

    @Test("Tasks already done are not waited for until the budget")
    func done() async {
        await waitForAll([Task {}], budget: .seconds(600))
    }
}
