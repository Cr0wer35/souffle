/// Attend des tâches, pas au-delà de `budget` ; celles qui tournent encore sont alors annulées.
/// Annulées avant de quitter le groupe : il attend ses propres tâches, dont celle qui les attend.
public func waitForAll(_ tasks: [Task<Void, Never>], budget: Duration) async {
    await withTaskGroup(of: Void.self) { group in
        group.addTask { for task in tasks { await task.value } }
        group.addTask { try? await Task.sleep(for: budget) }
        await group.next()
        tasks.forEach { $0.cancel() }
        group.cancelAll()
    }
}
