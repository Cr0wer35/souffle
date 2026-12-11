import SwiftUI

/// La pastille : noire, accents citron.
struct PillView: View {
    let model: PillModel

    var body: some View {
        HStack(spacing: 10) {
            content
        }
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(Color(white: 0.96))
        .padding(.horizontal, 16)
        .frame(height: 40)
        .background(Capsule().fill(Theme.ink))
        .shadow(color: .black.opacity(0.25), radius: 12, y: 6)
        .animation(.spring(duration: 0.35), value: model.phase)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .hidden:
            EmptyView()
        case .listening(let handsFree):
            if handsFree {
                Image(systemName: "lock.fill").foregroundStyle(Theme.lime400).font(.system(size: 11))
            }
            waveform
        case .processing:
            ProgressView().controlSize(.small).tint(Theme.lime400)
            Text("Mise en forme…")
        case .inserted(let words):
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.lime400)
            Text("Inséré · \(words) mot\(words > 1 ? "s" : "")")
        case .warning(let message):
            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange)
            Text(message).lineLimit(1)
        }
    }

    private var waveform: some View {
        HStack(spacing: 3) {
            ForEach(Array(model.levels.enumerated()), id: \.offset) { _, level in
                Capsule()
                    .fill(Theme.lime400)
                    .frame(width: 3, height: 4 + CGFloat(level) * 18)
            }
        }
        .frame(height: 22)
        .animation(.linear(duration: 0.08), value: model.levels)
    }
}
