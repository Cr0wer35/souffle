import AppKit
import SwiftUI

/// Mini fenêtre « Réglages Système › Accessibilité » : l'interrupteur de Souffle s'allume en boucle
/// tant que l'autorisation n'est pas donnée, pour montrer le geste attendu.
struct SettingsIllustration: View {
    let granted: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                ForEach([0xFF5F57, 0xFEBC2E, 0x28C840], id: \.self) { Circle().fill(Color(hex: UInt32($0))).frame(width: 9, height: 9) }
                Text("Accessibilité").font(AppFont.font(12, .semibold)).padding(.leading, 8)
            }
            .padding(12)
            Divider()
            VStack(spacing: 8) {
                settingsRow(name: "Terminal", icon: Color(hex: 0x2B2B2B), on: false)
                if granted {
                    souffleRow(on: true)
                } else {
                    PhaseAnimator([false, true]) { on in
                        souffleRow(on: on)
                    } animation: { on in
                        on ? .spring(duration: 0.35).delay(0.8) : .easeInOut(duration: 0.3).delay(1.4)
                    }
                }
            }
            .padding(12)
        }
        .frame(width: 300)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.white))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.border))
        .shadow(color: .black.opacity(0.08), radius: 18, y: 10)
    }

    private func souffleRow(on: Bool) -> some View {
        HStack(spacing: 10) {
            Image(nsImage: LogoImage.appIcon(size: 40)).resizable().frame(width: 22, height: 22)
            Text("Souffle").font(AppFont.font(13, .semibold))
            Spacer()
            Toggle("", isOn: .constant(on)).toggleStyle(.switch).tint(Color(hex: 0x34C759)).labelsHidden().allowsHitTesting(false)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(on ? Theme.lime50 : Theme.surface))
    }

    private func settingsRow(name: String, icon: Color, on: Bool) -> some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 5).fill(icon).frame(width: 22, height: 22)
            Text(name).font(AppFont.font(13))
            Spacer()
            Toggle("", isOn: .constant(on)).toggleStyle(.switch).labelsHidden().allowsHitTesting(false)
        }
        .padding(8)
    }
}
