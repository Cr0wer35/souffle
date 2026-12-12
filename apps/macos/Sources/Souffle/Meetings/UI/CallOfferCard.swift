import SouffleCore
import SwiftUI

/// La carte du début d'un appel, sur le bord droit, là où viendra la languette (tasks/notetaker/design.md, écran 1,
/// état 1) : la mascotte et son carnet, « Prendre des notes ? », le service, « Enregistrer », « Pas cette fois », et
/// de quoi prévenir les participants. Rien ne démarre sans un clic ; elle se retire seule (`CallOfferPolicy`).
struct CallOfferCard: View {
    let platform: CallPlatform
    let onRecord: () -> Void
    let onDecline: () -> Void

    static let width: CGFloat = 196

    var body: some View {
        VStack(spacing: 10) {
            MascotAnimation(animation: .mascotWriting, grayed: false).frame(width: 56, height: 56)
            VStack(spacing: 3) {
                Text("Prendre des notes ?").font(AppFont.font(15, .semibold))
                Text(MeetingRecord.defaultTitle(platform: platform)).font(AppFont.font(12))
                    .foregroundStyle(Color(white: 0.96, opacity: 0.7))
            }
            VStack(spacing: 6) {
                TabButton(title: "Enregistrer", systemImage: "record.circle", style: .prominent, action: onRecord)
                TabButton(title: "Pas cette fois", systemImage: "xmark", style: .onDark, action: onDecline)
            }
            Text("Pensez à prévenir les participants.").font(AppFont.font(11))
                .foregroundStyle(Color(white: 0.96, opacity: 0.6))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Color(white: 0.96))
        .padding(.vertical, 16)
        .padding(.horizontal, 14)
        .frame(width: Self.width)
        .background(
            UnevenRoundedRectangle(topLeadingRadius: 18, bottomLeadingRadius: 18)
                .fill(Theme.ink)
                .shadow(color: .black.opacity(0.22), radius: 10, x: -2, y: 4)
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(MeetingRecord.defaultTitle(platform: platform)) : prendre des notes ?")
    }
}
