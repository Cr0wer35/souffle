import AppKit
import SwiftUI

/// Aperçu de la pastille en écoute : barres animées en continu.
struct PillPreview: View {
    var body: some View {
        // 30 images par seconde suffisent pour ces barres ; le rythme de l'écran (jusqu'à 120) coûte pour rien.
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: 3) {
                ForEach(0..<14, id: \.self) { index in
                    let wave = (sin(time * 6 + Double(index) * 0.7) + 1) / 2
                    Capsule().fill(Theme.lime400).frame(width: 3, height: 5 + wave * 16)
                }
            }
            .frame(height: 22)
            .padding(.horizontal, 16)
            .frame(height: 40)
            .background(Capsule().fill(Theme.ink))
        }
    }
}
