import SouffleCore
import SwiftUI

/// Le compte rendu : le résumé, « Décisions », « Qui fait quoi », « Resté ouvert ». Un crayon et du gras disent ce qui
/// vient des notes de l'utilisateur. Chaque ligne datée porte son heure : un clic montre le passage dans la
/// transcription. Une section vide est masquée. Sans compte rendu, une phrase dit pourquoi, avec de quoi l'écrire quand c'est possible.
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
                Text("Claude lit la transcription et vos notes. Comptez jusqu’à une minute pour une heure de réunion.")
                    .font(AppFont.font(13)).foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: CardCorner.standard).fill(Theme.lime50))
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
                .buttonStyle(PrimaryButtonStyle())
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surfaceCard()
    }

    // MARK: - Compte rendu

    @ViewBuilder
    private func content(_ notes: MeetingNotes) -> some View {
        Text(notes.summary).font(AppFont.font(15)).lineSpacing(5).foregroundStyle(Theme.ink)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
        if !notes.decisions.isEmpty { points("Décisions", notes.decisions) }
        if !notes.actions.isEmpty { actions(notes.actions) }
        if !notes.openQuestions.isEmpty { points("Resté ouvert", notes.openQuestions) }
    }

    private func points(_ title: String, _ points: [NotePoint]) -> some View {
        section(title) {
            ForEach(Array(points.enumerated()), id: \.offset) { _, point in
                line(text(point.text, fromNote: point.fromNote), at: point.atMs) {
                    if point.fromNote != nil { pencil } else { Circle().fill(Theme.muted).frame(width: 5, height: 5) }
                }
            }
        }
    }

    /// La case à cocher tient la place de la puce ; une action venue d'une note se reconnaît à son texte en gras.
    private func actions(_ actions: [ActionItem]) -> some View {
        section("Qui fait quoi") {
            ForEach(Array(actions.enumerated()), id: \.offset) { index, action in
                let who = [action.owner, action.due].compactMap { $0 }.joined(separator: ", ")
                let what = text(action.text, fromNote: action.fromNote).strikethrough(action.done, color: Theme.muted)
                    .foregroundStyle(action.done ? Theme.secondaryText : Theme.ink)
                line(who.isEmpty ? what : what + Text("  \(who)").foregroundStyle(Theme.secondaryText), at: action.atMs) {
                    checkbox(action.done) { Task { await meetings.toggleAction(at: index, of: record) } }
                }
            }
        }
    }

    private func section(_ title: String, @ViewBuilder lines: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).headline(17).foregroundStyle(Theme.ink)
            lines()
        }
    }

    private func line(_ text: Text, at milliseconds: Int?, @ViewBuilder mark: () -> some View) -> some View {
        HStack(alignment: .top, spacing: 10) {
            mark().frame(width: 22, height: 22)
            text.font(AppFont.font(14)).lineSpacing(3).foregroundStyle(Theme.ink).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)
            time(milliseconds).padding(.top, 3)
        }
    }

    /// Le morceau qui vient d'une note de l'utilisateur est en gras.
    private func text(_ text: String, fromNote: String?) -> Text {
        guard let fromNote, let range = text.range(of: fromNote) else { return Text(text) }
        return Text(text[..<range.lowerBound]) + Text(text[range]).font(AppFont.font(14, .semibold)) + Text(text[range.upperBound...])
    }

    private var pencil: some View {
        Image(systemName: "pencil").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.lime700)
            .frame(width: 22, height: 22)
            .background(Circle().fill(Theme.lime100))
            .help("Vient de vos notes")
            .accessibilityLabel("Vient de vos notes")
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
        .accessibilityLabel(done ? "Marquer comme à faire" : "Marquer comme fait")
    }

    /// L'heure d'une ligne : un clic montre le passage dans la transcription.
    @ViewBuilder
    private func time(_ milliseconds: Int?) -> some View {
        if let milliseconds {
            Button { meetings.show(passageAt: milliseconds) } label: {
                Text(MeetingClock.label(milliseconds)).font(AppFont.font(12)).monospacedDigit()
                    .foregroundStyle(Theme.secondaryText)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .fixedSize()
            .help("Voir le passage")
        }
    }
}
