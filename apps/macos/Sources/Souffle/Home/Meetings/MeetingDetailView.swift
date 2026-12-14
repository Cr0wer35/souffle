import SouffleCore
import SwiftUI

/// La page d'une réunion : son en-tête, puis « Compte rendu », « Mes notes » ou « Transcription ». Assez large, la
/// transcription est à côté et les deux autres se partagent la gauche.
struct MeetingDetailView: View {
    /// Largeur du contenu à partir de laquelle la transcription tient à côté.
    static let twoColumnsWidth: CGFloat = 860

    /// Il y a une transcription à lire, et l'enregistrement est fini.
    static func canWriteNotes(_ record: MeetingRecord) -> Bool {
        record.status != .recording && !record.segments.isEmpty
    }

    @Bindable var meetings: MeetingsModel
    let record: MeetingRecord
    let shown: Bool

    private var recording: Bool { meetings.recordingIDs.contains(record.id) }
    private var showsAnswers: Bool { meetings.conversation?.isShown ?? false }

    var body: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width >= Self.twoColumnsWidth
            let page = wide && meetings.page == .transcript ? .report : meetings.page
            VStack(alignment: .leading, spacing: 18) {
                MeetingHeader(meetings: meetings, record: record, page: page).reveal(shown)
                if let writeError = meetings.writeError {
                    Text(writeError).font(AppFont.font(13)).foregroundStyle(StatusColors.amberText)
                }
                HStack(alignment: .top, spacing: 28) {
                    VStack(alignment: .leading, spacing: 18) {
                        TextSwitcher(choices: choices(wide: wide), selection: showsAnswers ? nil : page) {
                            meetings.page = $0
                            meetings.conversation?.isShown = false
                        }
                        Group {
                            if let conversation = meetings.conversation, conversation.isShown {
                                ConversationView(conversation: conversation)
                            } else {
                                content(page)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        // Pendant l'appel, les questions se posent dans la petite fenêtre ; sans compte rendu, l'écrire passe d'abord.
                        if meetings.capturedID == record.id, meetings.page != .userNotes {
                            Button(action: meetings.openCallWindow) {
                                Label("Poser une question sur l’appel", systemImage: "bubble.left.and.text.bubble.right")
                            }
                            .buttonStyle(SecondaryButtonStyle())
                            .help("Ouvre la petite fenêtre de l’appel")
                        } else if let conversation = meetings.conversation, !recording, record.notes != nil, Self.canWriteNotes(record) {
                            QuestionBar(conversation: conversation, placeholder: "Demandez quelque chose sur cette réunion…")
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    if wide { transcriptColumn.frame(width: proxy.size.width * 0.44) }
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
            Text("La transcription, vos notes et le compte rendu seront effacés de ce Mac. Ils ne pourront pas être récupérés.")
        }
    }

    private func choices(wide: Bool) -> [(value: MeetingsModel.Page, title: String)] {
        [(.report, "Compte rendu"), (.userNotes, "Mes notes")] + (wide ? [] : [(.transcript, "Transcription")])
    }

    @ViewBuilder
    private func content(_ page: MeetingsModel.Page) -> some View {
        switch page {
        case .report: ScrollIfLive { MeetingNotesColumn(meetings: meetings, record: record).padding(.bottom, 24) }
        case .userNotes: MeetingUserNotes(meetings: meetings, record: record)
        case .transcript: MeetingTranscriptView(meetings: meetings, record: record)
        }
    }

    private var transcriptColumn: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Transcription").headline(17)
            MeetingTranscriptView(meetings: meetings, record: record)
        }
        .padding(18)
        .frame(maxHeight: .infinity, alignment: .top)
        .surfaceCard()
    }

    private var deletionShown: Binding<Bool> {
        Binding(get: { meetings.pendingDeletion != nil }, set: { if !$0 { meetings.pendingDeletion = nil } })
    }
}
