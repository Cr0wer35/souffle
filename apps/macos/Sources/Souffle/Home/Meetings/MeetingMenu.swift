import SouffleCore
import SwiftUI

/// Le menu « … » d'une réunion : le style de son compte rendu, ce qu'on fait de la réunion, puis la suppression.
@MainActor
enum MeetingMenu {
    static let width: CGFloat = 346

    static func groups(for record: MeetingRecord, in meetings: MeetingsModel) -> [[MenuLine]] {
        [report(record, meetings), [
            .row(MenuChoice(title: "Renommer", icon: .pen) { meetings.titleDraft = record.title }),
            .row(MenuChoice(title: "Copier la transcription", icon: .copy, isEnabled: !record.segments.isEmpty) {
                meetings.copy(.transcript, of: record)
            }),
        ], [
            // Rien ne s'efface pendant l'enregistrement ni sa fermeture, comme pour l'interrupteur du Notetaker.
            .row(MenuChoice(title: "Supprimer la réunion…", icon: .trash, isEnabled: !meetings.recordingIDs.contains(record.id),
                            isDestructive: true) { meetings.pendingDeletion = record }),
        ]]
    }

    private static func report(_ record: MeetingRecord, _ meetings: MeetingsModel) -> [MenuLine] {
        guard MeetingDetailView.canWriteNotes(record) else { return [] }
        let free = !meetings.notesInProgress.contains(record.id)
        let shown = record.notes?.recipe.style
        var lines: [MenuLine] = [.tiles(title: "Style du compte rendu", ReportStyle.allCases.map { style in
            MenuChoice(title: style.title, picture: AnyView(ReportStylePicture(style: style)), isSelected: style == shown, isEnabled: free) {
                Task { await meetings.show(style, of: record) }
            }
        })]
        if let shown, shown != meetings.reportChoice.style {
            lines.append(.row(MenuChoice(title: "Garder ce style pour les suivantes", icon: .pin) { meetings.reportChoice.style = shown }))
        }
        if record.notes != nil {
            lines.append(.row(MenuChoice(title: "Réécrire le compte rendu", icon: .retry, isEnabled: free) {
                Task { await meetings.writeNotes(for: record.id, recipe: shown.map(meetings.reportChoice.recipe)) }
            }))
        }
        lines.append(.row(MenuChoice(title: "Personnaliser dans les réglages", icon: .sliders, opens: true) { meetings.openReportSettings() }))
        return lines
    }
}
