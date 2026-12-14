import SouffleCore
import SwiftUI

/// La petite fenêtre d'un appel (planche « Réunion-Fenêtre ») : le temps et les gestes de l'enregistrement, les notes
/// de l'utilisateur, et ce qui se dit. Repliée, elle redevient la languette.
struct CallWindowView: View {
    @Bindable var model: CallWindowModel
    let tab: RecordingTabModel
    let call: LiveCall

    static let size = CGSize(width: 340, height: 440)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            TextSwitcher(choices: [(.notes, "Mes notes"), (.live, "En direct")], selection: showsAnswers ? nil : model.tab) {
                model.tab = $0
                model.conversation?.isShown = false
            }
            content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            if call.notesRefused {
                Text("Vos notes n’ont pas pu être enregistrées. Souffle réessaie.")
                    .font(AppFont.font(12)).foregroundStyle(MeetingColors.amberText)
            }
            if let conversation = model.conversation {
                QuestionBar(conversation: conversation, placeholder: "Demandez à Souffle…")
            }
        }
        .padding(EdgeInsets(top: 12, leading: 14, bottom: 14, trailing: 14))
        .frame(width: Self.size.width, height: Self.size.height)
        .background(RoundedRectangle(cornerRadius: 20).fill(Color.white))
    }

    private var showsAnswers: Bool { model.conversation?.isShown ?? false }
    /// Une question restée sans réponse revient dans son champ : le curseur y reste, les notes ne le prennent pas.
    private var isWritingQuestion: Bool { !(model.conversation?.draft.isEmpty ?? true) }

    @ViewBuilder private var content: some View {
        if let conversation = model.conversation, conversation.isShown {
            ConversationView(conversation: conversation)
        } else {
            tabContent
        }
    }

    @ViewBuilder private var tabContent: some View {
        switch model.tab {
        case .notes:
            NotesEditor(text: Binding { call.notes } set: { call.notes = $0 },
                        placeholder: "Écrivez comme ça vient, même en abrégé. Le compte rendu partira de vos notes.",
                        takesFocus: !isWritingQuestion, onEscape: model.onFold)
        case .live:
            LiveTranscriptView(model: model, call: call, isPaused: isPaused)
        }
    }

    // MARK: - En-tête

    private var header: some View {
        HStack(spacing: 2) {
            HStack(spacing: 7) {
                if isPaused {
                    Image(systemName: "pause.fill").font(.system(size: 9, weight: .bold)).foregroundStyle(MeetingColors.amberText)
                } else {
                    Circle().fill(isReconnecting ? MeetingColors.amber : Color(hex: 0xFF3B30)).frame(width: 8, height: 8)
                }
                Text(clock).font(AppFont.font(14, .semibold)).monospacedDigit()
                if let note = isPaused ? "En pause" : isReconnecting ? "Reprise…" : nil {
                    Text(note).font(AppFont.font(13)).foregroundStyle(MeetingColors.amberText)
                }
            }
            .foregroundStyle(Theme.ink)
            .accessibilityElement(children: .combine)
            Spacer()
            if isPaused {
                HeaderButton(label: "Reprendre l’enregistrement", systemImage: "play.fill", action: tab.onResume)
            } else {
                HeaderButton(label: "Mettre en pause", systemImage: "pause.fill", action: tab.onPause)
            }
            HeaderButton(label: "Arrêter l’enregistrement", systemImage: "stop.fill", action: tab.onStop)
            HeaderButton(label: "Replier dans la languette", systemImage: "minus", action: model.onFold)
        }
        .frame(height: 32)
    }

    private var isPaused: Bool { tab.phase == .paused }
    private var isReconnecting: Bool { tab.phase == .reconnecting }
    private var clock: String { MeetingClock.label(Int(tab.recordedSeconds * 1000)) }
}

private struct HeaderButton: View {
    let label: String
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.secondaryText)
                .frame(width: 32, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }
}
