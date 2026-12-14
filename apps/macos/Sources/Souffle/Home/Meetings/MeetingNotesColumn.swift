import SouffleCore
import SwiftUI

/// Le compte rendu d'une réunion ; sans compte rendu, une phrase dit pourquoi, avec de quoi l'écrire quand c'est possible.
struct MeetingNotesColumn: View {
    @Bindable var meetings: MeetingsModel
    let record: MeetingRecord

    private enum NotesState {
        case writing
        /// `failure` : la dernière demande a échoué, les notes d'avant restent.
        case ready(MeetingNotes, failure: String?)
        /// `failed` : une demande a déjà échoué, le bouton dit « Réessayer ».
        case unavailable(String, failed: Bool)
    }

    private var state: NotesState {
        if meetings.notesInProgress.contains(record.id) { return .writing }
        let failure = record.notesFailure.map { "Le compte rendu n’a pas pu être écrit. \($0)." }
        if let notes = record.notes { return .ready(notes, failure: failure) }
        if let failure { return .unavailable(failure, failed: true) }
        return switch record.status {
        case .recording: .unavailable("Enregistrement en cours. Le compte rendu sera écrit à la fin de l’appel.", failed: false)
        // Sans raison gardée : un échec rapporté avant que la raison ne soit écrite.
        case .notesFailed: .unavailable("Le compte rendu n’a pas pu être écrit.", failed: true)
        case .transcribed, .notesReady: .unavailable("Le compte rendu n’a pas encore été écrit.", failed: false)
        case .interrupted: .unavailable("L’enregistrement a été interrompu. La transcription est gardée.", failed: false)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            switch state {
            case .writing:
                writing
            case .ready(let notes, let failure):
                if let failure { notice(failure, retry: true) }
                ReportView(notes: notes, toggleAction: { index in Task { await meetings.toggleAction(at: index, of: record) } },
                           showPassage: { meetings.show(passageAt: $0) })
            case .unavailable(let message, let failed):
                notice(message, retry: failed)
            }
        }
    }

    private var writing: some View {
        MascotNotice(animation: .mascotWriting, title: "Compte rendu en cours d’écriture…",
                     detail: "Claude lit la transcription et vos notes. Comptez jusqu’à une minute pour une heure de réunion.") { EmptyView() }
    }

    /// Une phrase, et le bouton qui écrit le compte rendu quand il y a une transcription à lire.
    private func notice(_ text: String, retry: Bool) -> some View {
        MascotNotice(animation: retry ? .mascotSleepy : .mascotIdle, title: text) {
            if MeetingDetailView.canWriteNotes(record) {
                Button(retry ? "Réessayer" : "Écrire le compte rendu") {
                    Task { await meetings.writeNotes(for: record.id) }
                }
                .buttonStyle(PrimaryButtonStyle())
            }
        }
    }
}
