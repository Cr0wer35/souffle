/// Ce qu'a donné une demande de notes à Claude.
public enum NotesResult: Equatable, Sendable {
    case written(MeetingNotes)
    /// Refus, réponse illisible ou coupée, erreur réseau : un libellé court, jamais du contenu de la réunion.
    case failed(reason: String)
}

/// Ce qu'une demande de notes change à la réunion. La décision est ici, pure ; le rédacteur ne fait que l'écrire.
public enum NotesUpdate: Equatable, Sendable {
    /// Les notes, avec les cases déjà cochées ; `title` : le nouveau titre, nil quand celui de la réunion reste.
    case notes(MeetingNotes, title: String?)
    /// La raison est gardée avec la réunion ; `status` : `notesFailed` sans notes, sinon l'état d'avant.
    case failure(reason: String, status: MeetingStatus)

    /// `record` : la réunion relue après la réponse de Claude, pour ne rien défaire de ce qui a changé pendant
    /// (titre choisi, case cochée).
    public static func after(_ result: NotesResult, for record: MeetingRecord) -> NotesUpdate {
        switch result {
        case .written(let notes):
            // Le titre de l'enregistrement (« Appel Google Meet ») laisse la place à celui des notes ; un titre
            // choisi par l'utilisateur reste.
            let replacesTitle = !notes.title.isEmpty && record.title == MeetingRecord.defaultTitle(platform: record.platform)
            return .notes(notes.keepingDone(from: record.notes), title: replacesTitle ? notes.title : nil)
        case .failed(let reason):
            // Une régénération ratée garde le compte rendu d'avant, et son état.
            return .failure(reason: reason, status: record.notes == nil ? .notesFailed : record.status)
        }
    }
}
