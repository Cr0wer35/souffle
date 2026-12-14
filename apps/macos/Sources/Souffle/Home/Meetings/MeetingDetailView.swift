import SouffleCore
import SwiftUI

/// La page d'une réunion : son en-tête, puis « Compte rendu », « Mes notes », « Questions » ou « Transcription ». Assez
/// large, les deux premiers se partagent la gauche et les deux autres un volet à droite.
struct MeetingDetailView: View {
    /// Largeur du contenu à partir de laquelle le volet tient à côté.
    static let twoColumnsWidth: CGFloat = 860

    /// Il y a une transcription à lire, et l'enregistrement est fini.
    static func canWriteNotes(_ record: MeetingRecord) -> Bool {
        record.status != .recording && !record.segments.isEmpty
    }

    private static let sideWidth: CGFloat = 400
    private static let mainChoices: [(value: MeetingsModel.Page, title: String, icon: LineIcon)] =
        [(.report, "Compte rendu", .report), (.userNotes, "Mes notes", .pen)]
    private static let sideChoices: [(value: MeetingsModel.Page, title: String, icon: LineIcon)] =
        [(.questions, "Questions", .bubble), (.transcript, "Transcription", .voice)]

    @Bindable var meetings: MeetingsModel
    let record: MeetingRecord
    let shown: Bool

    private var recording: Bool { meetings.recordingIDs.contains(record.id) }

    var body: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width >= Self.twoColumnsWidth
            let page = wide ? meetings.mainPage : meetings.page
            VStack(alignment: .leading, spacing: 18) {
                MeetingHeader(meetings: meetings, record: record, page: page).reveal(shown)
                if let writeError = meetings.writeError {
                    Text(writeError).font(AppFont.font(13)).foregroundStyle(StatusColors.amberText)
                }
                HStack(alignment: .top, spacing: 24) {
                    VStack(alignment: .leading, spacing: 18) {
                        TextSwitcher(choices: wide ? Self.mainChoices : Self.mainChoices + Self.sideChoices, selection: page,
                                     select: meetings.show)
                        content(page).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    if wide { sideColumn }
                }
                .reveal(shown, order: 1)
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        }
        // La transcription avance sous les yeux pendant l'appel ; le stockage la reçoit toutes les 5 s.
        .task(id: recording) {
            while recording, (try? await Task.sleep(for: .seconds(5))) != nil { await meetings.refreshOpened() }
        }
        .confirmationDialog("Supprimer cette réunion\u{00A0}?", isPresented: deletionShown, presenting: meetings.pendingDeletion) { _ in
            Button("Supprimer", role: .destructive) { Task { await meetings.confirmDeletion() } }
            Button("Annuler", role: .cancel) { meetings.pendingDeletion = nil }
        } message: { _ in
            Text("La transcription, vos notes, le compte rendu et vos questions seront effacés de ce Mac. Ils ne pourront pas être récupérés.")
        }
    }

    @ViewBuilder
    private func content(_ page: MeetingsModel.Page) -> some View {
        switch page {
        case .report: ScrollIfLive { MeetingNotesColumn(meetings: meetings, record: record).padding(.bottom, 24) }
        case .userNotes: MeetingUserNotes(meetings: meetings, record: record)
        case .questions: ConversationView(conversation: meetings.conversation(of: record.id))
        case .transcript: MeetingTranscriptView(meetings: meetings, record: record)
        }
    }

    private var sideColumn: some View {
        VStack(alignment: .leading, spacing: 14) {
            TextSwitcher(choices: Self.sideChoices, selection: meetings.sidePage, onSurface: true, select: meetings.show)
            content(meetings.sidePage).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(14)
        .frame(width: Self.sideWidth)
        .background(RoundedRectangle(cornerRadius: 20).fill(Theme.surface))
    }

    private var deletionShown: Binding<Bool> {
        Binding(get: { meetings.pendingDeletion != nil }, set: { if !$0 { meetings.pendingDeletion = nil } })
    }
}
