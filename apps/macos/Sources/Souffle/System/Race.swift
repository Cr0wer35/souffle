import os

/// Lance `work` hors du thread principal et rend son résultat, ou `fallback` si le budget est dépassé.
/// L'appel AX qui traîne finit seul en arrière-plan (borné par le timeout de messagerie) ; son résultat est ignoré.
func race<T: Sendable>(budget: Duration, fallback: T, work: @escaping @Sendable () -> T) async -> T {
    await withCheckedContinuation { continuation in
        let resumed = OSAllocatedUnfairLock(initialState: false)
        let finish: @Sendable (T) -> Void = { value in
            let first = resumed.withLock { done in
                defer { done = true }
                return !done
            }
            if first { continuation.resume(returning: value) }
        }
        Task.detached(priority: .userInitiated) { finish(work()) }
        Task.detached {
            try? await Task.sleep(for: budget)
            finish(fallback)
        }
    }
}
