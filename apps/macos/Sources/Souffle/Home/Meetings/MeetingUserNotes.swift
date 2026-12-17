import SouffleCore
import SwiftUI

/// « Mes notes » sur la page d'une réunion : celles prises pendant l'appel, à relire et à compléter. Pendant
/// l'enregistrement elles s'écrivent dans la petite fenêtre, à un seul endroit à la fois.
struct MeetingUserNotes: View {
    let meetings: MeetingsModel
    let record: MeetingRecord

    var body: some View {
        if meetings.capturedID == record.id {
            VStack(alignment: .leading, spacing: 12) {
                Text("Pendant l’appel, vos notes s’écrivent dans la petite fenêtre, devant votre réunion.")
                    .font(AppFont.font(14)).foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Ouvrir la petite fenêtre") { meetings.openCallWindow() }.buttonStyle(SecondaryButtonStyle())
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else if meetings.recordingIDs.contains(record.id) {
            Text("Fin de la réunion… Vos notes arrivent ici dans un instant.")
                .font(AppFont.font(14)).foregroundStyle(Theme.secondaryText)
        } else {
            VStack(alignment: .leading, spacing: 12) {
                RichNotesEditor(text: Binding(get: { meetings.userNotes.text(of: record) },
                                              set: { meetings.userNotes.type($0, for: record.id) }),
                                formatting: meetings.formatting,
                                placeholder: "Pas de note pour cette réunion. Vous pouvez en écrire ici.")
                if meetings.userNotes.isRefused(record.id) {
                    Text("Vos notes n’ont pas pu être enregistrées. Souffle réessaie à la prochaine frappe.")
                        .font(AppFont.font(12)).foregroundStyle(StatusColors.amberText)
                } else {
                    Text("Gardées sur ce Mac. Souffle s’en sert pour écrire le compte rendu et répondre à vos questions.")
                        .font(AppFont.font(12)).foregroundStyle(Theme.secondaryText)
                }
            }
            .padding(.bottom, 16)
        }
    }
}
