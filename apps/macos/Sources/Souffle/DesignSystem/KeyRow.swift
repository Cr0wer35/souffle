import AppKit
import SwiftUI

struct KeyRow: View {
    let title: String
    let subtitle: String
    let placeholder: String
    @Binding var text: String
    let valid: Bool
    let create: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(AppFont.font(14, .semibold))
                Text(subtitle).font(AppFont.font(12)).foregroundStyle(Theme.secondaryText)
            }
            .frame(width: 110, alignment: .leading)

            SecureField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(AppFont.font(14))
                .padding(.horizontal, 12)
                .frame(height: 40)
                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.surface))

            if valid {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(Theme.lime600)
                    .transition(.scale.combined(with: .opacity))
            } else {
                Button("Créer ma clé", action: create)
                    .buttonStyle(.link)
                    .font(AppFont.font(13, .medium))
            }
        }
        .padding(14)
        .surfaceCard(highlighted: valid)
        .animation(.spring(duration: 0.35, bounce: 0.4), value: valid)
    }
}
