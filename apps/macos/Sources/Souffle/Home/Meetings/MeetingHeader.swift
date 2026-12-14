import SouffleCore
import SwiftUI

/// L'en-tête d'une réunion : le retour, le titre, une ligne qui la situe, et deux icônes, « Copier » et « … ».
struct MeetingHeader: View {
    @Bindable var meetings: MeetingsModel
    let record: MeetingRecord
    /// Ce que la page montre : c'est ce que « Copier » copie.
    let page: MeetingsModel.Page
    @FocusState private var editsTitle: Bool
    @Environment(\.rendersStillAnimations) private var rendersStill

    private var recording: Bool { meetings.recordingIDs.contains(record.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { meetings.backToList() } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left").font(.system(size: 10, weight: .semibold))
                    Text("Réunions")
                }
                .font(AppFont.font(13, .medium)).foregroundStyle(Theme.secondaryText)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            HStack(alignment: .top, spacing: 12) {
                title.frame(maxWidth: .infinity, alignment: .leading)
                if recording { RecordingButton(meetings: meetings, short: true, height: 36, isClosing: meetings.capturedID != record.id) }
                HStack(spacing: 2) {
                    copyButton
                    menu
                }
            }
            HStack(spacing: 8) {
                Text(situation).font(AppFont.font(13)).foregroundStyle(Theme.secondaryText).lineLimit(1)
                // Prête, ou sans compte rendu : la page le dit déjà.
                if record.status == .recording || record.status == .interrupted {
                    let status = MeetingLabels.status(record.status, writingNotes: false)
                    MeetingChip(text: status.text, style: status.style, icon: record.status == .recording ? "circle.fill" : nil)
                }
            }
        }
    }

    /// « Google Meet · lundi 14 décembre, 9:52 · 42 min · 3 voix ».
    private var situation: String {
        [record.platform?.displayName, MeetingLabels.dateAndTime(record.startedAt), MeetingLabels.duration(of: record),
         MeetingLabels.voices(of: record)].compactMap { $0 }.joined(separator: " · ")
    }

    /// Modifié en place : Entrée enregistre, Échap annule.
    @ViewBuilder
    private var title: some View {
        if meetings.titleDraft != nil {
            TextField("Titre de la réunion", text: Binding(get: { meetings.titleDraft ?? "" }, set: { meetings.titleDraft = $0 }))
                .textFieldStyle(.plain)
                .font(AppFont.font(28, .semibold))
                .focused($editsTitle)
                .onAppear { editsTitle = true }
                .onSubmit { Task { await meetings.commitTitle() } }
                .onExitCommand { meetings.titleDraft = nil }
        } else {
            Text(record.title).headline(28).lineLimit(2)
        }
    }

    private var copyButton: some View {
        let copied = meetings.justCopied == page
        return Button { meetings.copy(page, of: record) } label: {
            icon(copied ? "checkmark" : "doc.on.doc", color: copied ? Theme.lime700 : Theme.secondaryText)
        }
        .buttonStyle(.plain)
        .disabled(meetings.text(of: page, record) == nil)
        .opacity(meetings.text(of: page, record) == nil ? 0.4 : 1)
        .help(copied ? "Copié" : copyLabel)
        .accessibilityLabel(copyLabel)
    }

    private var copyLabel: String {
        switch page {
        case .report: "Copier le compte rendu"
        case .userNotes: "Copier vos notes"
        case .transcript: "Copier la transcription"
        }
    }

    /// ImageRenderer ne dessine pas un `Menu` : l'icône seule sur les images.
    @ViewBuilder
    private var menu: some View {
        if rendersStill {
            icon("ellipsis", color: Theme.secondaryText)
        } else {
            Menu {
                Button("Renommer") { meetings.titleDraft = record.title }
                if record.notes != nil, MeetingDetailView.canWriteNotes(record) {
                    Button("Régénérer le compte rendu") { Task { await meetings.writeNotes(for: record.id) } }
                        .disabled(meetings.notesInProgress.contains(record.id))
                }
                Button("Copier la transcription") { meetings.copy(.transcript, of: record) }
                    .disabled(record.segments.isEmpty)
                Divider()
                // Rien ne s'efface pendant l'enregistrement ni sa fermeture, comme pour l'interrupteur du Notetaker.
                Button("Supprimer la réunion…", role: .destructive) { meetings.pendingDeletion = record }
                    .disabled(recording)
            } label: {
                icon("ellipsis", color: Theme.secondaryText)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Renommer, régénérer, supprimer")
            .accessibilityLabel("Autres actions")
        }
    }

    private func icon(_ name: String, color: Color) -> some View {
        Image(systemName: name).font(.system(size: 14, weight: .medium)).foregroundStyle(color)
            .frame(width: 36, height: 36)
            .contentShape(Rectangle())
    }
}
