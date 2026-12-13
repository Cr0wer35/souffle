import SouffleCore
import SwiftUI

/// Le compte rendu d'une réunion : en-tête (fil « Réunions › », titre modifiable, étiquettes), actions, puis le
/// compte rendu à gauche et la transcription à droite. Sous la largeur confortable, une seule colonne : la
/// transcription s'ouvre en panneau depuis le bouton « Transcription ».
struct MeetingDetailView: View {
    /// Largeur du contenu à partir de laquelle les deux colonnes tiennent côte à côte.
    static let twoColumnsWidth: CGFloat = 860

    /// Il y a une transcription à lire, et l'enregistrement est fini.
    static func canWriteNotes(_ record: MeetingRecord) -> Bool {
        record.status != .recording && !record.segments.isEmpty
    }

    @Bindable var meetings: MeetingsModel
    let record: MeetingRecord
    let shown: Bool

    private var recording: Bool { meetings.recordingIDs.contains(record.id) }

    var body: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width >= Self.twoColumnsWidth
            VStack(alignment: .leading, spacing: 20) {
                header.reveal(shown)
                actions(wide: wide).reveal(shown, order: 1)
                if let writeError = meetings.writeError {
                    Text(writeError).font(AppFont.font(13)).foregroundStyle(MeetingColors.amberText)
                }
                Group {
                    if wide {
                        HStack(alignment: .top, spacing: 28) {
                            ScrollIfLive { MeetingNotesColumn(meetings: meetings, record: record).padding(.bottom, 24) }
                                .frame(maxWidth: .infinity)
                            transcriptColumn.frame(width: proxy.size.width * 0.44)
                        }
                    } else {
                        ScrollIfLive { MeetingNotesColumn(meetings: meetings, record: record).padding(.bottom, 24) }
                    }
                }
                .reveal(shown, order: 2)
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
            .overlay(alignment: .trailing) {
                if !wide && meetings.transcriptPanelOpen { transcriptPanel(width: min(440, proxy.size.width * 0.72)) }
            }
            .animation(Motion.reveal, value: meetings.transcriptPanelOpen)
        }
        // La transcription avance sous les yeux pendant l'appel ; le stockage la reçoit toutes les 5 s.
        .task(id: recording) {
            while recording, (try? await Task.sleep(for: .seconds(5))) != nil { await meetings.refreshOpened() }
        }
        .confirmationDialog("Supprimer cette réunion\u{00A0}?", isPresented: deletionShown, presenting: meetings.pendingDeletion) { _ in
            Button("Supprimer", role: .destructive) { Task { await meetings.confirmDeletion() } }
            Button("Annuler", role: .cancel) { meetings.pendingDeletion = nil }
        } message: { _ in
            Text("La transcription et le compte rendu seront effacés de ce Mac. Ils ne pourront pas être récupérés.")
        }
    }

    // MARK: - En-tête

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { meetings.backToList() } label: {
                HStack(spacing: 4) {
                    Text("Réunions")
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                }
                .font(AppFont.font(13, .medium)).foregroundStyle(Theme.secondaryText)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            title
            HStack(spacing: 6) {
                if let platform = record.platform { MeetingChip(text: platform.displayName) }
                MeetingChip(text: MeetingLabels.dateAndTime(record.startedAt))
                MeetingChip(text: MeetingLabels.duration(of: record))
                MeetingChip(text: MeetingLabels.voices(of: record))
                let status = MeetingLabels.status(record.status, writingNotes: meetings.notesInProgress.contains(record.id))
                MeetingChip(text: status.text, style: status.style, icon: record.status == .recording ? "circle.fill" : nil)
            }
        }
    }

    /// Le titre, modifié en place : un clic sur le crayon, Entrée enregistre, Échap annule.
    @ViewBuilder
    private var title: some View {
        if meetings.titleDraft != nil {
            TextField("Titre de la réunion", text: Binding(get: { meetings.titleDraft ?? "" }, set: { meetings.titleDraft = $0 }))
                .textFieldStyle(.plain)
                .font(AppFont.font(28, .semibold))
                .onSubmit { Task { await meetings.commitTitle() } }
                .onExitCommand { meetings.titleDraft = nil }
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(record.title).headline(30).lineLimit(2)
                Button { meetings.titleDraft = record.title } label: {
                    Image(systemName: "pencil").font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.secondaryText)
                }
                .buttonStyle(.plain)
                .help("Renommer")
                .accessibilityLabel("Renommer la réunion")
            }
        }
    }

    // MARK: - Actions

    private func actions(wide: Bool) -> some View {
        HStack(spacing: 8) {
            // Un seul bouton vert par page : arrêter, copier le compte rendu, ou l'écrire (`MeetingNotesColumn`).
            if recording { RecordingButton(meetings: meetings) }
            if record.notes == nil {
                Button("Copier la transcription") { meetings.copy(record) }
                    .buttonStyle(SecondaryButtonStyle())
                    .disabled(record.segments.isEmpty)
            } else {
                Button { meetings.copy(record) } label: { Text("Copier le compte rendu").lineLimit(1).fixedSize() }
                    .buttonStyle(PrimaryButtonStyle(accent: true))
                Button("Envoyer par mail") { meetings.email(record) }
                    .buttonStyle(SecondaryButtonStyle())
            }
            if record.notes != nil, Self.canWriteNotes(record), !meetings.notesInProgress.contains(record.id) {
                Button("Régénérer") { Task { await meetings.writeNotes(for: record.id) } }
                    .buttonStyle(SecondaryButtonStyle())
                    .help("Réécrire le compte rendu à partir de la transcription")
            }
            if !wide {
                Button { meetings.transcriptPanelOpen.toggle() } label: {
                    Label("Transcription", systemImage: "text.bubble")
                }
                .buttonStyle(SecondaryButtonStyle(selected: meetings.transcriptPanelOpen))
            }
            Spacer()
            Button { meetings.pendingDeletion = record } label: {
                Image(systemName: "trash").font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.secondaryText)
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(recording)
            .opacity(recording ? 0.4 : 1)
            .help(recording ? Self.recordingHint : "Supprimer la réunion")
            .accessibilityLabel("Supprimer la réunion")
        }
    }

    /// Même règle que l'interrupteur du Notetaker : rien ne s'efface pendant l'enregistrement ni sa fermeture.
    static let recordingHint = "Arrêtez l’enregistrement en cours pour la supprimer."

    // MARK: - Transcription

    private var transcriptColumn: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Transcription").headline(17)
            MeetingTranscriptView(meetings: meetings, record: record)
        }
        .padding(18)
        .frame(maxHeight: .infinity, alignment: .top)
        .surfaceCard(cornerRadius: 18)
    }

    private func transcriptPanel(width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Transcription").headline(17)
                Spacer()
                Button { meetings.transcriptPanelOpen = false } label: {
                    Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.secondaryText)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Fermer la transcription")
            }
            MeetingTranscriptView(meetings: meetings, record: record)
        }
        .padding(18)
        .frame(width: width)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(RoundedRectangle(cornerRadius: 18).fill(Color.white).shadow(color: Theme.lime950.opacity(0.14), radius: 24, x: -6))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.border))
        .transition(.move(edge: .trailing).combined(with: .opacity))
    }

    private var deletionShown: Binding<Bool> {
        Binding(get: { meetings.pendingDeletion != nil }, set: { if !$0 { meetings.pendingDeletion = nil } })
    }
}

/// Bouton secondaire : contour fin sur fond clair, à côté d'un bouton principal.
private struct SecondaryButtonStyle: ButtonStyle {
    var selected = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .lineLimit(1).fixedSize()
            .font(AppFont.font(14, .semibold))
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 16)
            .frame(height: 44)
            .background(RoundedRectangle(cornerRadius: 12).fill(selected ? Theme.lime100 : Color.white))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(selected ? Theme.lime400 : Theme.border))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(duration: 0.2), value: configuration.isPressed)
    }
}
