import SouffleCore
import SwiftUI

/// Le compte rendu, dans l'ordre du design : « En bref », « Décisions », « Qui fait quoi », « Points restés
/// ouverts ». Chaque ligne datée porte son heure : un clic met le passage en valeur dans la transcription. Une
/// section vide est masquée. Sans compte rendu, une phrase dit pourquoi, avec de quoi l'écrire quand c'est possible.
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
                content(notes)
            case .unavailable(let message, let failed):
                notice(message, retry: failed)
            }
        }
    }

    private var writing: some View {
        HStack(spacing: 14) {
            AnimationView(animation: .mascotWriting, playback: .loop).frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 3) {
                Text("Compte rendu en cours d’écriture…").font(AppFont.font(15, .semibold)).foregroundStyle(Theme.ink)
                Text("Claude lit la transcription. Comptez jusqu’à une minute pour une heure de réunion.")
                    .font(AppFont.font(13)).foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18).fill(Theme.lime50))
    }

    /// Une phrase, et le bouton qui écrit le compte rendu quand il y a une transcription à lire.
    private func notice(_ text: String, retry: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(text).font(AppFont.font(14)).foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            if MeetingDetailView.canWriteNotes(record) {
                Button(retry ? "Réessayer" : "Écrire le compte rendu") {
                    Task { await meetings.writeNotes(for: record.id) }
                }
                .buttonStyle(PrimaryButtonStyle(accent: true))
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surfaceCard(cornerRadius: 18)
    }

    // MARK: - Compte rendu

    @ViewBuilder
    private func content(_ notes: MeetingNotes) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("En bref", color: Theme.lime950)
            Text(notes.summary).font(AppFont.font(14)).lineSpacing(4).foregroundStyle(Theme.lime950)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18).fill(Theme.lime200))
        if !notes.decisions.isEmpty { points("Décisions", notes.decisions, bullet: Theme.lime500) }
        if !notes.actions.isEmpty { actions(notes.actions) }
        if !notes.openQuestions.isEmpty { points("Points restés ouverts", notes.openQuestions, bullet: MeetingColors.amber) }
    }

    private func points(_ title: String, _ points: [NotePoint], bullet: Color) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle(title)
            ForEach(Array(points.enumerated()), id: \.offset) { _, point in
                HStack(alignment: .top, spacing: 10) {
                    Circle().fill(bullet).frame(width: 6, height: 6).padding(.top, 7)
                    Text(point.text).font(AppFont.font(14)).foregroundStyle(Theme.ink).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                    time(point.atMs)
                }
            }
        }
    }

    private func actions(_ actions: [ActionItem]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Qui fait quoi")
            VStack(spacing: 0) {
                ForEach(Array(actions.enumerated()), id: \.offset) { index, action in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        checkbox(action.done) { Task { await meetings.toggleAction(at: index, of: record) } }
                        Text(action.text).font(AppFont.font(14))
                            .foregroundStyle(action.done ? Theme.secondaryText : Theme.ink)
                            .strikethrough(action.done, color: Theme.muted)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                        if let owner = action.owner { MeetingChip(text: owner, style: .lime) }
                        if let due = action.due {
                            Text(due).font(AppFont.font(12)).foregroundStyle(Theme.secondaryText).fixedSize()
                        }
                        time(action.atMs)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    if index < actions.count - 1 { Rectangle().fill(Theme.border).frame(height: 1) }
                }
            }
            .surfaceCard(cornerRadius: 16)
        }
    }

    private func checkbox(_ done: Bool, toggle: @escaping () -> Void) -> some View {
        Button(action: toggle) {
            ZStack {
                RoundedRectangle(cornerRadius: 4).fill(done ? Theme.lime400 : Color.white)
                RoundedRectangle(cornerRadius: 4).stroke(done ? Theme.lime600 : Theme.muted, lineWidth: 1.5)
                if done {
                    Image(systemName: "checkmark").font(.system(size: 9, weight: .heavy)).foregroundStyle(Theme.lime950)
                }
            }
            .frame(width: 16, height: 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .alignmentGuide(.firstTextBaseline) { $0.height - 3 }
        .accessibilityLabel(done ? "Marquer comme à faire" : "Marquer comme fait")
    }

    /// L'heure d'une ligne : un clic montre le passage dans la transcription.
    @ViewBuilder
    private func time(_ milliseconds: Int?) -> some View {
        if let milliseconds {
            Button { meetings.show(passageAt: milliseconds) } label: {
                Text(MeetingClock.label(milliseconds)).font(AppFont.font(11, .medium)).monospacedDigit()
                    .foregroundStyle(Theme.secondaryText)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Capsule().fill(Theme.surface))
            }
            .buttonStyle(.plain)
            .fixedSize()
            .help("Voir le passage")
        }
    }

    private func sectionTitle(_ title: String, color: Color = Theme.ink) -> some View {
        Text(title).headline(17).foregroundStyle(color)
    }
}
