import SwiftUI

/// La fin d'une réunion enregistrée, au même endroit que la languette (tasks/notetaker/design.md, écran 1, état 5) :
/// la mascotte contente, « Compte rendu prêt », la durée et le nombre d'actions, « Ouvrir ». Se retire seule.
struct NotesReadyCard: View {
    /// « 42 min · 3 actions ».
    let detail: String
    let edge: ScreenEdge
    let onOpen: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            AnimationView(animation: .mascotHappy, playback: .once).frame(width: 56, height: 56)
            VStack(spacing: 3) {
                Text("Compte rendu prêt").font(AppFont.font(15, .semibold))
                Text(detail).font(AppFont.font(12)).foregroundStyle(Color(white: 0.96, opacity: 0.7))
            }
            TabButton(title: "Ouvrir", systemImage: "doc.text", style: .prominent, action: onOpen)
        }
        .edgeCard(edge)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Compte rendu prêt, \(detail)")
    }
}
