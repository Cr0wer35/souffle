import SwiftUI

/// Plus un mot depuis trois minutes : la carte prend la place de la languette et demande si la réunion est terminée. Elle part
/// dès que quelqu'un reparle (`MeetingSilence`).
struct EndQuestionCard: View {
    let stopsAlone: Bool
    let edge: ScreenEdge
    let onStop: () -> Void
    let onContinue: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            MascotAnimation(animation: .mascotSleepy, grayed: false).frame(width: 56, height: 56)
            VStack(spacing: 3) {
                Text("Votre réunion est terminée ?").font(AppFont.font(15, .semibold))
                Text(detail).font(AppFont.font(12)).foregroundStyle(Theme.secondaryText)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 6) {
                TabButton(title: "Arrêter", icon: .stop, style: .prominent, action: onStop)
                TabButton(title: "Continuer", style: .plain, action: onContinue)
            }
        }
        .edgeCard(edge)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Votre réunion est terminée ? \(detail)")
    }

    private var detail: String {
        stopsAlone ? "Sans réponse en 5 minutes, Souffle l’arrête." : "Plus un mot depuis un moment."
    }
}
