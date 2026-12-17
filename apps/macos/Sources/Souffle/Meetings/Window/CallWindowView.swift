import SouffleCore
import SwiftUI

/// La petite fenêtre d'un appel (planche « Réunion-Fenêtre ») : le temps et les gestes de l'enregistrement, les notes
/// de l'utilisateur, et ce qui se dit. Repliée, elle redevient la languette.
struct CallWindowView: View {
    @Bindable var model: CallWindowModel
    let tab: RecordingTabModel
    let call: LiveCall

    static let size = CGSize(width: 372, height: 500)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            TextSwitcher(choices: [(.notes, "Mes notes", .pen), (.live, "En direct", .voice), (.questions, "Questions", .bubble)],
                         selection: model.tab, fills: true) { model.tab = $0 }
            content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            if call.notesRefused {
                Text("Vos notes n’ont pas pu être enregistrées. Souffle réessaie.")
                    .font(AppFont.font(12)).foregroundStyle(StatusColors.amberText)
            }
        }
        .padding(EdgeInsets(top: 12, leading: 14, bottom: 14, trailing: 14))
        .frame(width: Self.size.width, height: Self.size.height)
        .background(RoundedRectangle(cornerRadius: 20).fill(Color.white))
    }

    @ViewBuilder private var content: some View {
        switch model.tab {
        case .notes:
            RichNotesEditor(text: Binding { call.notes } set: { call.notes = $0 }, formatting: model.formatting,
                            placeholder: "Écrivez comme ça vient, même en abrégé. Le compte rendu partira de vos notes.",
                            takesFocus: true, onEscape: model.onFold)
        case .live:
            LiveTranscriptView(model: model, call: call, isPaused: isPaused)
        case .questions:
            if let conversation = model.conversation { ConversationView(conversation: conversation, takesFocus: true) }
        }
    }

    // MARK: - En-tête

    private var header: some View {
        HStack(spacing: 2) {
            HStack(spacing: 7) {
                if isPaused {
                    LineIconView(icon: .pause, size: 13, weight: 4).foregroundStyle(StatusColors.amberText)
                } else {
                    Circle().fill(isReconnecting ? StatusColors.amber : Color(hex: 0xFF3B30)).frame(width: 8, height: 8)
                }
                Text(clock).font(AppFont.font(14, .semibold)).monospacedDigit()
                if let note = isPaused ? "En pause" : isReconnecting ? "Reprise…" : nil {
                    Text(note).font(AppFont.font(13)).foregroundStyle(StatusColors.amberText)
                }
            }
            .foregroundStyle(Theme.ink)
            .accessibilityElement(children: .combine)
            Spacer()
            if isPaused {
                HeaderButton(label: "Reprendre l’enregistrement", icon: .play, action: tab.onResume)
            } else {
                HeaderButton(label: "Mettre en pause", icon: .pause, action: tab.onPause)
            }
            HeaderButton(label: "Arrêter l’enregistrement", icon: .stop, action: tab.onStop)
            HeaderButton(label: "Replier dans la languette", icon: .minus, action: model.onFold)
        }
        .frame(height: 32)
    }

    private var isPaused: Bool { tab.phase == .paused }
    private var isReconnecting: Bool { tab.phase == .reconnecting }
    private var clock: String { MeetingClock.label(Int(tab.recordedSeconds * 1000)) }
}

private struct HeaderButton: View {
    let label: String
    let icon: LineIcon
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            LineIconView(icon: icon, size: 16, weight: 2.6).foregroundStyle(Theme.secondaryText)
                .frame(width: 32, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }
}
