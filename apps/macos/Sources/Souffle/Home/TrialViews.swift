import SwiftUI

/// En haut de l'Accueil : les jours d'essai restants, puis « Essai terminé ».
struct TrialBanner: View {
    let title: String
    let isOver: Bool
    let useOwnKeys: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: isOver ? "hourglass.bottomhalf.filled" : "hourglass")
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.lime700)
            Text(title).font(AppFont.font(13, .semibold)).foregroundStyle(Theme.lime950)
            Spacer(minLength: 12)
            if isOver {
                Button("Utiliser mes propres clés", action: useOwnKeys).buttonStyle(.plain)
                    .font(AppFont.font(13, .semibold)).foregroundStyle(Theme.lime700)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.lime100))
    }
}

/// « Essai terminé », par-dessus la fenêtre : montré quand une dictée vient d'être refusée, jamais pendant.
struct TrialOverView: View {
    let useOwnKeys: () -> Void
    let dismiss: () -> Void

    var body: some View {
        ZStack {
            Color.white.opacity(0.82)
            VStack(spacing: 14) {
                AnimationView(animation: .mascotSleepy).frame(width: 130, height: 130)
                Text("Essai terminé").headline(28)
                Text("Vos 15\u{00A0}jours d’essai sont passés. Avec vos propres clés ElevenLabs et Anthropic, Souffle continue comme avant. Votre historique et votre progression restent sur ce Mac.")
                    .font(AppFont.font(15)).foregroundStyle(Theme.secondaryText)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Utiliser mes propres clés", action: useOwnKeys)
                    .buttonStyle(PrimaryButtonStyle())
                    .keyboardShortcut(.defaultAction)
                    .padding(.top, 6)
                Button("Plus tard", action: dismiss)
                    .buttonStyle(.plain).keyboardShortcut(.cancelAction)
                    .font(AppFont.font(13, .medium)).foregroundStyle(Theme.secondaryText)
            }
            .padding(36)
            .frame(width: 420)
            .background(RoundedRectangle(cornerRadius: 28).fill(Color.white))
            .overlay(RoundedRectangle(cornerRadius: 28).stroke(Theme.border))
            .shadow(color: Theme.lime950.opacity(0.12), radius: 30, y: 14)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Essai terminé")
    }
}
