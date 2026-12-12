import SouffleCore
import SwiftUI

/// Le compte rendu, dans l'ordre du design : « En bref », « Décisions », « Qui fait quoi ». Sans compte rendu,
/// une phrase dit pourquoi.
struct MeetingNotesColumn: View {
    let record: MeetingRecord

    var body: some View {
        if let notes = record.notes {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 8) {
                    sectionTitle("En bref", color: Theme.lime950)
                    Text(notes.summary).font(AppFont.font(14)).lineSpacing(4).foregroundStyle(Theme.lime950)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 18).fill(Theme.lime200))
                if !notes.decisions.isEmpty { decisions(notes.decisions) }
                if !notes.actions.isEmpty { actions(notes.actions) }
            }
        } else {
            Text(missingNotes)
                .font(AppFont.font(14)).foregroundStyle(Theme.secondaryText)
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .surfaceCard(cornerRadius: 18)
        }
    }

    private var missingNotes: String {
        switch record.status {
        case .recording: "Enregistrement en cours. Le compte rendu sera écrit à la fin de l’appel."
        case .transcribed: "Le compte rendu est en cours de rédaction."
        case .notesReady, .notesFailed: "Le compte rendu n’a pas pu être écrit. La transcription est gardée."
        case .interrupted: "L’enregistrement a été interrompu : pas de compte rendu. La transcription est gardée."
        }
    }

    private func decisions(_ decisions: [String]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Décisions")
            ForEach(Array(decisions.enumerated()), id: \.offset) { _, decision in
                HStack(alignment: .top, spacing: 10) {
                    Circle().fill(Theme.lime500).frame(width: 6, height: 6).padding(.top, 7)
                    Text(decision).font(AppFont.font(14)).foregroundStyle(Theme.ink).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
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
                        RoundedRectangle(cornerRadius: 4).stroke(Theme.muted, lineWidth: 1.5).frame(width: 14, height: 14)
                            .alignmentGuide(.firstTextBaseline) { $0.height - 2 }
                        Text(action.text).font(AppFont.font(14)).foregroundStyle(Theme.ink).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                        if let owner = action.owner { MeetingChip(text: owner, style: .lime) }
                        if let due = action.due {
                            Text(due).font(AppFont.font(12)).foregroundStyle(Theme.secondaryText).fixedSize()
                        }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    if index < actions.count - 1 { Rectangle().fill(Theme.border).frame(height: 1) }
                }
            }
            .surfaceCard(cornerRadius: 16)
        }
    }

    private func sectionTitle(_ title: String, color: Color = Theme.ink) -> some View {
        Text(title).headline(17).foregroundStyle(color)
    }
}
