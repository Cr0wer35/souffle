import Foundation

/// Départ d'un enregistrement : la réunion est créée sur disque d'abord. Les captures, et donc l'envoi du son à
/// ElevenLabs, ne démarrent qu'une fois la création réussie ; sinon rien ne démarre.
public enum RecordingStart {
    @MainActor
    public static func begin(_ record: MeetingRecord, in store: any MeetingStore, startCapture: () -> Void) async -> Bool {
        do {
            try await store.save(record)
        } catch {
            return false
        }
        startCapture()
        return true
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

    /// `created` : la réunion avait bien été créée sur disque au départ.
    public init(status: MeetingStatus, failureReason: String?, wantsNotes: Bool, created: Bool, write: FinalWrite) {
        switch write {
        case .meetingGone:
            // Absente sans avoir jamais été créée : rien n'a été enregistré, ce n'est pas une suppression.
            end = created ? .deleted : .notSaved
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
