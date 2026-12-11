import SwiftUI

/// La pastille : noire, accents citron (gamme 400 #9de833 / 950 #192e05).
struct PillView: View {
    let model: PillModel

    private static let lime = Color(red: 0.616, green: 0.910, blue: 0.200)
    private static let deepGreen = Color(red: 0.098, green: 0.180, blue: 0.020)
    private static let ink = Color(red: 0.078, green: 0.078, blue: 0.078)
    private static let muted = Color(red: 0.64, green: 0.65, blue: 0.62)

    var body: some View {
        HStack(spacing: 10) {
            content
        }
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(Color(white: 0.96))
        .padding(.horizontal, 16)
        .frame(height: 40)
        .background(Capsule().fill(Self.ink))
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
                Image(systemName: "lock.fill").foregroundStyle(Self.lime).font(.system(size: 11))
            }
            waveform
        case .processing:
            ProgressView().controlSize(.small).tint(Self.lime)
            Text("Mise en forme…")
        case .inserted(let words):
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Self.lime)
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
                    .fill(Self.lime)
                    .frame(width: 3, height: 4 + CGFloat(level) * 18)
            }
        }
        .frame(height: 22)
        .animation(.linear(duration: 0.08), value: model.levels)
    }
}
