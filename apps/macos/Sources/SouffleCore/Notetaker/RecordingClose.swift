import Foundation

/// Départ d'un enregistrement : la réunion est créée sur disque d'abord. Les captures, et donc l'envoi du son à
/// ElevenLabs, ne démarrent qu'une fois la création réussie ; sinon rien ne démarre.
public enum RecordingStart {
    /// Lève l'erreur de la création (sa cause va au journal) ; la capture ne démarre qu'après une création réussie.
    /// `isStillWanted` est relu après elle : Souffle a pu être quitté entre-temps, et la réunion vide est retirée.
    @MainActor
    public static func begin(_ record: MeetingRecord, in store: any MeetingStore, isStillWanted: () -> Bool = { true },
                             startCapture: () -> Void) async throws {
        try await store.save(record)
        guard isStillWanted() else { return try await store.delete(record.id) }
        startCapture()
    }
}

/// Ce qu'a donné l'écriture finale d'une réunion enregistrée.
public enum FinalWrite: Sendable {
    case written
    /// Supprimée pendant l'enregistrement ou sa fermeture : rien n'a été recréé.
    case meetingGone
    case failed
}

/// Ce que montre la fin d'un enregistrement.
public enum RecordingEnd: Equatable, Sendable {
    /// « Réunion enregistrée ».
    case saved
    /// Arrêtée sur un échec, gardée comme interrompue avec ce qui a été transcrit.
    case stopped(reason: String)
    /// L'écriture finale a échoué : « La réunion n’a pas pu être enregistrée ».
    case notSaved
    /// L'utilisateur l'a supprimée : rien à montrer.
    case deleted
}

/// La fin d'un enregistrement, une fois l'écriture finale tentée : ce qu'on montre, et si les notes partent.
public struct RecordingClose: Equatable, Sendable {
    public let end: RecordingEnd
    public let requestsNotes: Bool

    public init(status: MeetingStatus, failureReason: String?, wantsNotes: Bool, write: FinalWrite) {
        switch write {
        case .meetingGone:
            // Créée avant toute capture (`RecordingStart`) : absente à la fin, elle a été supprimée.
            end = .deleted
        case .failed:
            end = .notSaved
        case .written:
            end = status == .interrupted ? .stopped(reason: failureReason ?? "Source perdue") : .saved
        }
        requestsNotes = wantsNotes && end == .saved
    }

    public init(end: RecordingEnd, requestsNotes: Bool) {
        self.end = end
        self.requestsNotes = requestsNotes
    }
}
