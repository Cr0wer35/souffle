import SouffleCore
import SwiftUI

/// La carte du début d'un appel, sur le bord de l'écran, là où viendra la languette (tasks/notetaker/design.md, écran 1,
/// état 1) : la mascotte et son carnet, « Prendre des notes ? », le service, « Enregistrer », « Pas cette fois », et
/// un lien qui copie un message pour prévenir les participants. Rien ne démarre sans un clic ; elle se retire seule
/// (`CallOfferPolicy`).
struct CallOfferCard: View {
    let platform: CallPlatform
    let consentCopied: Bool
    let edge: ScreenEdge
    let onRecord: () -> Void
    let onDecline: () -> Void
    let onCopyConsent: () -> Void

    /// Copié pour le chat de l'appel. Texte à faire relire par un juriste avant diffusion (plan, Phase 7).
    static let consentMessage = "Je prends des notes de cet appel avec Souffle\u{00A0}: le son est transcrit et résumé par "
        + "des services en ligne, sans enregistrement audio gardé. Dites-moi si vous préférez que je m’en abstienne."

    var body: some View {
        VStack(spacing: 10) {
            MascotAnimation(animation: .mascotWriting, grayed: false).frame(width: 56, height: 56)
            VStack(spacing: 3) {
                Text("Prendre des notes\u{00A0}?").font(AppFont.font(15, .semibold))
                Text(MeetingRecord.defaultTitle(platform: platform)).font(AppFont.font(12))
                    .foregroundStyle(Color(white: 0.96, opacity: 0.7))
            }
            VStack(spacing: 6) {
                TabButton(title: "Enregistrer", systemImage: "record.circle", style: .prominent, action: onRecord)
                TabButton(title: "Pas cette fois", systemImage: "xmark", style: .onDark, action: onDecline)
            }
            Button(action: onCopyConsent) {
                Text(consentCopied ? "Message copié" : "Copier un message pour prévenir")
                    .font(AppFont.font(11, .medium))
                    .underline(!consentCopied)
                    .foregroundStyle(consentCopied ? Theme.lime400 : Color(white: 0.96, opacity: 0.7))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .buttonStyle(.plain)
            .help(Self.consentMessage)
        }
        .edgeCard(edge)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(MeetingRecord.defaultTitle(platform: platform))\u{00A0}: prendre des notes\u{00A0}?")
    }
}
