import SwiftUI

/// La pastille : noire, accents citron.
/// Écoute → l'onde suit la voix ; relâchement → les mêmes barres deviennent une vague qui parcourt
/// la pastille pendant la mise en forme ; collé → coche.
struct PillView: View {
    let model: PillModel

    var body: some View {
        HStack(spacing: 10) {
            if showsMascot {
                PillMascot(model: model).transition(.scale(scale: 0.6).combined(with: .opacity))
            }
            if case .listening(let handsFree, let command) = model.phase {
                if command {
                    Image(systemName: "wand.and.stars")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.lime400)
                        .transition(.scale.combined(with: .opacity))
                }
                if handsFree {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.lime400)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            if showsBars {
                VoiceBars(model: model)
                    .transition(.opacity)
            }
            if case .inserted = model.phase {
                InsertedCheck()
            }
            if case .warning(let message) = model.phase {
                Image(systemName: "exclamationmark")
                    .font(.system(size: 12, weight: .heavy))
                    .foregroundStyle(Color(hex: 0x3A2200))
                    .frame(width: 20, height: 20)
                    .background(Circle().fill(Color(hex: 0xFFB454)))
                Text(message).lineLimit(1).font(.system(size: 13, weight: .medium))
            }
        }
        .foregroundStyle(Color(white: 0.96))
        .padding(.horizontal, 14)
        .frame(height: 40)
        .background(Capsule().fill(Theme.ink))
        .shadow(color: .black.opacity(0.25), radius: 12, y: 6)
        .animation(.spring(duration: 0.4, bounce: 0.25), value: model.phase)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var showsMascot: Bool {
        switch model.phase {
        case .listening, .processing, .inserted: true
        case .hidden, .warning: false
        }
    }

    private var showsBars: Bool {
        switch model.phase {
        case .listening, .processing: true
        case .hidden, .inserted, .warning: false
        }
    }
}

/// La coche du texte collé : le cercle s'ouvre, puis la coche se trace (macOS 26 et plus ; avant, le cercle seul s'anime).
private struct InsertedCheck: View {
    var body: some View {
        Group {
            if #available(macOS 26.0, *) {
                Image(systemName: "checkmark")
                    .font(.system(size: 13, weight: .bold))
                    .transition(.symbolEffect(.drawOn))
            } else {
                Image(systemName: "checkmark")
                    .font(.system(size: 13, weight: .bold))
            }
        }
        .foregroundStyle(Theme.lime950)
        .frame(width: 22, height: 22)
        .background(Circle().fill(Theme.lime400))
        .transition(.scale(scale: 0.4).combined(with: .opacity))
    }
}

/// Barres dessinées à chaque image de l'écran : un seul Canvas, aucune mise en page par barre.
private struct VoiceBars: View {
    let model: PillModel

    private static let count = 18
    private static let barWidth: CGFloat = 3
    private static let spacing: CGFloat = 3
    private static let minHeight: CGFloat = 3
    private static let maxHeight: CGFloat = 24
    /// Durée du fondu entre l'onde de la voix et la vague de chargement.
    private static let morphDuration = 0.35

    /// Forme en cloche : les barres du centre réagissent plus que celles des bords.
    private static let weights: [Double] = (0..<count).map { index in
        let center = Double(count - 1) / 2
        let distance = (Double(index) - center) / (Double(count) * 0.3)
        return 0.3 + 0.7 * exp(-distance * distance)
    }

    var body: some View {
        TimelineView(.animation) { _ in
            // Lu à chaque image : la TimelineView réévalue ce bloc au rythme de l'écran.
            let time = PillModel.now
            Canvas { canvas, size in
                draw(in: &canvas, size: size, time: time)
            }
            .frame(width: CGFloat(Self.count) * (Self.barWidth + Self.spacing) - Self.spacing, height: Self.maxHeight)
        }
    }

    private func draw(in canvas: inout GraphicsContext, size: CGSize, time: Double) {
        let level = Double(model.displayLevel(at: time))
        let morph: Double = model.phase == .processing
            ? min(1, max(0, (time - model.processingStartedAt) / Self.morphDuration))
            : 0

        for index in 0..<Self.count {
            let i = Double(index)
            // Voix : hauteur selon le niveau, avec un léger mouvement propre à chaque barre.
            let wobble = 0.82 + 0.18 * sin(time * 7.3 + i * 1.7)
            let breathing = 0.06 * (0.5 + 0.5 * sin(time * 2.2 + i * 0.4)) // vivant même en silence
            let voice = min(1, level * Self.weights[index] * wobble + breathing)
            // Chargement : une vague qui parcourt la pastille de gauche à droite.
            let wave = pow(0.5 + 0.5 * sin(time * 6.5 - i * 0.55), 2)
            let loading = 0.12 + 0.38 * wave

            let amount = voice + (loading - voice) * morph
            let opacity = 1 - morph * (0.55 - 0.55 * wave)
            let height = Self.minHeight + (Self.maxHeight - Self.minHeight) * CGFloat(amount)
            let rect = CGRect(
                x: CGFloat(index) * (Self.barWidth + Self.spacing),
                y: (size.height - height) / 2,
                width: Self.barWidth,
                height: height
            )
            canvas.fill(
                Path(roundedRect: rect, cornerRadius: Self.barWidth / 2),
                with: .color(Theme.lime400.opacity(opacity))
            )
        }
    }
}
