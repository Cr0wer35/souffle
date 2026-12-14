import SouffleCore
import SwiftUI

/// « Questions » : le fil, puis les questions proposées et le champ. La même dans la petite fenêtre et sur la page.
struct ConversationView: View {
    @Bindable var conversation: MeetingConversation
    /// Ouverte par un clic sur l'onglet de la petite fenêtre : on est là pour écrire.
    var takesFocus = false
    @Environment(\.rendersStillAnimations) private var rendersStill

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Group {
                if conversation.exchanges.isEmpty {
                    invitation
                } else if rendersStill {
                    thread.frame(maxHeight: .infinity, alignment: .top).clipped()
                } else {
                    ScrollView { thread.background(ScrollFollower(followsEnd: $conversation.followsEnd)) }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            QuestionBar(conversation: conversation, takesFocus: takesFocus)
        }
    }

    private var invitation: some View {
        VStack(spacing: 8) {
            AnimationView(animation: .mascotIdle).frame(width: 60, height: 60)
            Text(conversation.isLive ? "J’écoute l’appel avec vous.\nDemandez-moi ce que vous voulez."
                                     : "J’ai suivi cette réunion.\nDemandez-moi ce que vous voulez.")
                .font(AppFont.font(14)).lineSpacing(3).foregroundStyle(Theme.secondaryText)
                .multilineTextAlignment(.center)
        }
    }

    private var thread: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(conversation.exchanges) { exchange in
                question(exchange.question)
                let isWriting = conversation.writing == exchange.id
                let answer = MeetingAnswer(exchange.answer, isWriting: isWriting)
                if answer.isEmpty {
                    waiting
                } else {
                    AnswerCard(conversation: conversation, exchange: exchange, answer: answer, isWriting: isWriting)
                        .padding(.bottom, 6)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, 4)
    }

    private func question(_ text: String) -> some View {
        Text(text).font(AppFont.font(14, .medium)).foregroundStyle(Theme.lime950)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(UnevenRoundedRectangle(topLeadingRadius: 14, bottomLeadingRadius: 14, bottomTrailingRadius: 4,
                                               topTrailingRadius: 14).fill(Theme.lime100))
            .padding(.leading, 48)
            .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private var waiting: some View {
        HStack(spacing: 6) {
            AnimationView(animation: .mascotWriting).frame(width: 40, height: 40)
            Text("Souffle relit la réunion…").font(AppFont.font(14)).foregroundStyle(Theme.secondaryText)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Une réponse : son texte, l'objet en tête quand c'est un mail, et ce qu'on en fait une fois écrite.
private struct AnswerCard: View {
    let conversation: MeetingConversation
    let exchange: MeetingExchange
    let answer: MeetingAnswer
    let isWriting: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let subject = answer.subject {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    LineIconView(icon: .mail, size: 15).foregroundStyle(Theme.secondaryText).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3 }
                    Text(subject).font(AppFont.font(13, .semibold)).foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Objet\u{00A0}: \(subject)")
                .padding(.horizontal, 14).padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .bottom) { Theme.border.frame(height: 1) }
            }
            if !answer.blocks.isEmpty { blocks.padding(.horizontal, 14).padding(.vertical, 12) }
            if !isWriting { actions.padding(.horizontal, 8).padding(.bottom, 8) }
        }
        .background(RoundedRectangle(cornerRadius: 16).fill(Color.white))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.border))
    }

    private var blocks: some View {
        VStack(alignment: .leading, spacing: 7) {
            ForEach(Array(answer.blocks.enumerated()), id: \.offset) { index, block in
                switch block {
                case .heading(let title):
                    Text(title).font(AppFont.font(14, .semibold)).foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, index == 0 ? 0 : 9)
                        .accessibilityAddTraits(.isHeader)
                case .paragraph(let line): self.line(line)
                case .bullet(let line):
                    HStack(alignment: .top, spacing: 9) {
                        Circle().fill(Theme.lime400).frame(width: 5, height: 5).padding(.top, 7)
                        self.line(line)
                    }
                }
            }
            if exchange.isCut, !isWriting {
                Text("Réponse arrêtée avant la fin.").font(AppFont.font(12)).foregroundStyle(Theme.secondaryText)
            }
        }
        .textSelection(.enabled)
    }

    private func line(_ text: String) -> some View {
        Text(text).font(AppFont.font(14)).lineSpacing(3).foregroundStyle(Theme.ink)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var actions: some View {
        let copied = conversation.justCopied == exchange.id
        return HStack(spacing: 4) {
            AnswerButton(title: copied ? "Copié" : "Copier", icon: copied ? .check : .copy, isDone: copied) { conversation.copy(exchange) }
                .accessibilityLabel("Copier la réponse")
            // « Le dernier mail » : sur un plus ancien, la demande porterait sur un autre.
            if answer.subject != nil, exchange.id == conversation.exchanges.last?.id {
                AnswerButton(title: MeetingQuestion.shorter.title, icon: nil, isDone: false) { conversation.ask(.shorter) }
            }
        }
    }
}

private struct AnswerButton: View {
    let title: String
    let icon: LineIcon?
    let isDone: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon { LineIconView(icon: icon, size: 14) }
                Text(title).font(AppFont.font(13, .medium))
            }
            .foregroundStyle(isDone ? Theme.lime700 : Theme.secondaryText)
            .padding(.horizontal, 8).frame(height: 30)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
