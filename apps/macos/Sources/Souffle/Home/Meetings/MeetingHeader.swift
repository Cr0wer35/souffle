import SouffleCore
import SwiftUI

/// L'en-tête d'une réunion : le retour, le titre, une ligne qui la situe, et deux icônes, « Copier » et « … ».
struct MeetingHeader: View {
    @Bindable var meetings: MeetingsModel
    let record: MeetingRecord
    /// Ce que la page montre : c'est ce que « Copier » copie.
    let page: MeetingsModel.Page

    private var recording: Bool { meetings.recordingIDs.contains(record.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { meetings.backToList() } label: {
                HStack(spacing: 6) {
                    LineIconView(icon: .back, size: 14, weight: 2.6)
                    Text("Toutes les réunions")
                }
                .font(AppFont.font(13, .semibold)).foregroundStyle(Theme.ink)
                .padding(.leading, 10).padding(.trailing, 14).frame(height: 34)
                .background(Capsule().fill(Theme.surface))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .keyboardShortcut("[", modifiers: .command)
            .help("Revenir à la liste (⌘[)")
            .padding(.bottom, 8)
            HStack(alignment: .top, spacing: 12) {
                title.frame(maxWidth: .infinity, alignment: .leading)
                if recording { RecordingButton(meetings: meetings, height: 36, isClosing: meetings.capturedID != record.id) }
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
                    Tag(text: status.text, style: status.style, icon: record.status == .recording ? .record : nil)
                }
            }
        }
    }

    /// « Google Meet · lundi 14 décembre, 9:52 · 42 min · 3 voix ».
    private var situation: String {
        [record.platform?.displayName, MeetingLabels.dateAndTime(record.startedAt), MeetingLabels.duration(of: record),
         MeetingLabels.voices(of: record)].compactMap { $0 }.joined(separator: " · ")
    }

    /// Un clic le modifie en place : Entrée ou un clic ailleurs enregistre, Échap annule.
    @ViewBuilder
    private var title: some View {
        if meetings.titleDraft != nil {
            TextField("Titre de la réunion", text: Binding(get: { meetings.titleDraft ?? "" }, set: { meetings.titleDraft = $0 }))
                .textFieldStyle(.plain)
                .headline(28)
                .focusedOnAppear { Task { await meetings.commitTitle() } }
                .onSubmit { Task { await meetings.commitTitle() } }
                .onExitCommand { meetings.titleDraft = nil }
        } else {
            Button { meetings.titleDraft = record.title } label: {
                Text(record.title).headline(28).lineLimit(2).multilineTextAlignment(.leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Renommer")
        }
    }

    private var copyButton: some View {
        let copied = meetings.justCopied == page
        let isEmpty = meetings.isEmpty(page, of: record)
        return Button { meetings.copy(page, of: record) } label: {
            icon(copied ? .check : .copy, color: copied ? Theme.lime700 : Theme.secondaryText)
        }
        .buttonStyle(.plain)
        .disabled(isEmpty)
        .opacity(isEmpty ? 0.4 : 1)
        .help(copied ? "Copié" : copyLabel)
        .accessibilityLabel(copyLabel)
    }

    private var copyLabel: String {
        switch page {
        case .report, .questions: "Copier le compte rendu"
        case .userNotes: "Copier vos notes"
        case .transcript: "Copier la transcription"
        }
    }

    private var menu: some View {
        DropMenu(name: "Autres actions", width: MeetingMenu.width) { MeetingMenu.groups(for: record, in: meetings) } label: {
            icon(.more, color: Theme.secondaryText)
        }
    }

    private func icon(_ icon: LineIcon, color: Color) -> some View {
        LineIconView(icon: icon, size: 18, weight: icon == .more ? 2.8 : 1.9).foregroundStyle(color)
            .frame(width: 36, height: 36)
            .contentShape(Rectangle())
    }
}
