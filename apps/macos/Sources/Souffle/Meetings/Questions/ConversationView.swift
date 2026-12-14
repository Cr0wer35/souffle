import SouffleCore
import SwiftUI

/// Les questions et leurs réponses, la dernière question en haut : une réponse se lit depuis son début.
struct ConversationView: View {
    let conversation: MeetingConversation

    var body: some View {
        ScrollViewReader { proxy in
            ScrollIfLive {
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(conversation.exchanges) { exchange in
                        row(exchange).id(exchange.id)
                    }
                }
                .padding(.bottom, 8)
            }
            .onAppear { proxy.scrollTo(conversation.exchanges.last?.id, anchor: .top) }
            .onChange(of: conversation.exchanges.last?.id) { _, id in
                withAnimation(Motion.reveal) { proxy.scrollTo(id, anchor: .top) }
            }
            .onChange(of: conversation.isAsking) { _, _ in proxy.scrollTo(conversation.exchanges.last?.id, anchor: .top) }
        }
    }

    private func row(_ exchange: MeetingConversation.Exchange) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(exchange.question).font(AppFont.font(14)).foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.surface))
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.leading, 40)
            if let answer = exchange.answer {
                text(answer)
                copyButton(exchange)
            } else {
                Text("Souffle relit la réunion…").font(AppFont.font(14)).foregroundStyle(Theme.secondaryText)
            }
        }
    }

    private func text(_ answer: MeetingAnswer) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(answer.blocks.enumerated()), id: \.offset) { index, block in
                switch block {
                case .paragraph(let line):
                    self.line(line).padding(.top, index == 0 ? 0 : 6)
                case .bullet(let line):
                    HStack(alignment: .top, spacing: 9) {
                        Circle().fill(Theme.ink).frame(width: 4, height: 4).padding(.top, 7)
                        self.line(line)
                    }
                    .padding(.leading, 4)
                }
            }
        }
        .textSelection(.enabled)
    }

    private func line(_ text: String) -> some View {
        Text(text).font(AppFont.font(14)).lineSpacing(3).foregroundStyle(Theme.ink)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func copyButton(_ exchange: MeetingConversation.Exchange) -> some View {
        let copied = conversation.justCopied == exchange.id
        return Button { conversation.copy(exchange) } label: {
            Label(copied ? "Copié" : "Copier", systemImage: copied ? "checkmark" : "doc.on.doc")
                .font(AppFont.font(12, .medium)).foregroundStyle(copied ? Theme.lime700 : Theme.secondaryText)
                .frame(height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Copier la réponse")
    }
}
