import Foundation
import Observation

/// Les notes tapées sur la page d'une réunion terminée : montrées tout de suite, écrites pendant la frappe, et par
/// `flush()` avant de quitter la page, de réécrire le compte rendu ou de fermer Souffle. Le texte tapé reste celui
/// qu'on montre pour toute la session : une liste relue avant l'écriture ne ramène jamais l'ancien.
@MainActor
@Observable
public final class UserNoteDrafts {
    private var texts: [UUID: String] = [:]
    /// Les réunions dont la dernière écriture a été refusée ; elle est refaite à la prochaine frappe ou au prochain `flush()`.
    private var refused: Set<UUID> = []
    @ObservationIgnored private var unsaved: Set<UUID> = []
    @ObservationIgnored private var scheduled = false
    /// Une écriture à la fois, dans l'ordre : un ancien texte n'arrive jamais après le nouveau.
    @ObservationIgnored private var writing: Task<Void, Never>?
    @ObservationIgnored private let delay: Duration
    @ObservationIgnored private let save: @MainActor (String, UUID) async throws -> Void

    public init(delay: Duration = .seconds(1), save: @escaping @MainActor (String, UUID) async throws -> Void) {
        self.delay = delay
        self.save = save
    }

    public func text(of record: MeetingRecord) -> String {
        texts[record.id] ?? record.userNotes
    }

    public func type(_ text: String, for id: UUID) {
        texts[id] = text
        unsaved.insert(id)
        guard !scheduled else { return }
        scheduled = true
        Task {
            try? await Task.sleep(for: delay)
            scheduled = false
            await flush()
        }
    }

    public func forget(_ id: UUID) {
        texts[id] = nil
        unsaved.remove(id)
        refused.remove(id)
    }

    public func isRefused(_ id: UUID) -> Bool { refused.contains(id) }

    public func flush() async {
        let previous = writing
        let task = Task {
            await previous?.value
            for id in unsaved { await write(id) }
        }
        writing = task
        await task.value
    }

    private func write(_ id: UUID) async {
        guard let text = texts[id] else { return }
        do {
            try await save(text, id)
            if texts[id] == text { unsaved.remove(id) }
            refused.remove(id)
        } catch MeetingStoreError.notFound {
            forget(id)
        } catch {
            refused.insert(id)
        }
    }
}
