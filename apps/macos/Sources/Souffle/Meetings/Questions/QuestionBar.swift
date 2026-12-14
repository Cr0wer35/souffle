import SouffleCore
import SwiftUI

/// « Demandez à Souffle… » : les raccourcis, puis le champ et son bouton. La même dans la petite fenêtre et sur la page.
struct QuestionBar: View {
    @Bindable var conversation: MeetingConversation
    let placeholder: String
    @FocusState private var focused: Bool
    @Environment(\.rendersStillAnimations) private var rendersStill

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let failure = conversation.failure {
                Text(failure).font(AppFont.font(13)).foregroundStyle(MeetingColors.amberText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !conversation.isShown {
                HStack(spacing: 8) {
                    ForEach(conversation.shortcuts, id: \.self) { shortcut($0) }
                }
            }
            field
        }
    }

    private func shortcut(_ question: MeetingQuestion) -> some View {
        Button { conversation.ask(question) } label: {
            Text(question.title).font(AppFont.font(13, .medium)).lineLimit(1).fixedSize()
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
                    Text(conversation.draft.isEmpty ? placeholder : conversation.draft)
                        .foregroundStyle(conversation.draft.isEmpty ? Theme.secondaryText : Theme.ink)
                } else {
                    TextField(placeholder, text: $conversation.draft)
                        .textFieldStyle(.plain)
                        .foregroundStyle(Theme.ink)
                        .focused($focused)
                        .onSubmit(send)
                }
            }
            .font(AppFont.font(14))
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: send) {
                Image(systemName: "arrow.up").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.lime950)
                    .frame(width: 32, height: 32)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Theme.lime400))
            }
            .buttonStyle(.plain)
            .disabled(conversation.isAsking)
            .opacity(conversation.isAsking ? 0.4 : 1)
            .help("Envoyer")
            .accessibilityLabel("Envoyer la question")
        }
        .padding(.leading, 16).padding(.trailing, 5)
        .frame(height: 42)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.white))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(focused ? Theme.lime400 : Theme.border))
    }

    /// Champ vide : le bouton y place le curseur.
    private func send() {
        conversation.askDraft()
        focused = true
    }
}
