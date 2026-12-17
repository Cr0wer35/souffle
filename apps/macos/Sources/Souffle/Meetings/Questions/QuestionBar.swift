import SouffleCore
import SwiftUI

/// Les questions proposées, puis le champ et son bouton, qui arrête la réponse pendant qu'elle s'écrit.
struct QuestionBar: View {
    @Bindable var conversation: MeetingConversation
    let takesFocus: Bool
    @FocusState private var focused: Bool
    @Environment(\.rendersStillAnimations) private var rendersStill

    private static let placeholder = "Demandez à Souffle…"

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if let failure = conversation.failure {
                Text(failure).font(AppFont.font(13)).foregroundStyle(StatusColors.amberText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            FlowLayout(spacing: 6) {
                ForEach(conversation.shortcuts, id: \.self) { shortcut($0) }
            }
            .disabled(conversation.isAsking)
            .opacity(conversation.isAsking ? 0.5 : 1)
            field
        }
        .onAppear { if takesFocus { focused = true } }
    }

    private func shortcut(_ question: MeetingQuestion) -> some View {
        Button { conversation.ask(question) } label: {
            Text(question.title).font(AppFont.font(13, .medium)).lineLimit(1)
                .foregroundStyle(Theme.lime950)
                .padding(.horizontal, 12).frame(height: 30)
                .background(Capsule().fill(Theme.lime100))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var field: some View {
        HStack(spacing: 8) {
            Group {
                if rendersStill {
                    // ImageRenderer ne dessine pas un champ de saisie.
                    Text(conversation.draft.isEmpty ? Self.placeholder : conversation.draft)
                        .foregroundStyle(conversation.draft.isEmpty ? Theme.secondaryText : Theme.ink)
                } else {
                    TextField(Self.placeholder, text: $conversation.draft)
                        .textFieldStyle(.plain)
                        .foregroundStyle(Theme.ink)
                        .focused($focused)
                        .onSubmit(send)
                }
            }
            .font(AppFont.font(14))
            .frame(maxWidth: .infinity, alignment: .leading)
            sendButton
        }
        .padding(.leading, 14).padding(.trailing, 5)
        .frame(height: 42)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.white))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(focused ? Theme.lime400 : Theme.border))
    }

    private var sendButton: some View {
        let isAsking = conversation.isAsking
        let label = isAsking ? "Arrêter la réponse" : "Envoyer la question"
        return Button { isAsking ? conversation.stop() : send() } label: {
            LineIconView(icon: isAsking ? .stop : .arrowUp, size: isAsking ? 14 : 16, weight: 2.6)
                .foregroundStyle(Theme.lime950)
                .frame(width: 32, height: 32)
                .background(RoundedRectangle(cornerRadius: 10).fill(Theme.lime400))
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }

    /// Champ vide : le bouton y place le curseur.
    private func send() {
        conversation.askDraft()
        focused = true
    }
}
