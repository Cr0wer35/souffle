import SwiftUI

/// Un avertissement sous un réglage, en orange : ce que Souffle ne peut pas régler seul, et où le régler.
struct SettingWarning: View {
    let message: String
    var button: (title: String, action: () -> Void)?

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color(hex: 0xC26A00))
            Text(message)
                .font(AppFont.font(13)).foregroundStyle(Color(hex: 0x8A4B00))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if let button { Button(button.title, action: button.action) }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0xFFF4E0)))
        .padding(.horizontal, 20).padding(.bottom, 14)
    }
}

extension SettingWarning {
    /// fn choisie pour dicter alors que macOS s'en sert aussi (`MacKeyboardConflicts.globeKeyHasAction`).
    static var globeKey: SettingWarning {
        SettingWarning(message: "fn ouvre aussi un panneau de macOS (emoji ou langue). Réglez «\u{00A0}Appuyer sur la touche 🌐\u{00A0}» sur «\u{00A0}Ne rien faire\u{00A0}», ou choisissez ⌥\u{00A0}droite.",
                       button: ("Ouvrir les réglages Clavier", MacKeyboardConflicts.openKeyboardSettings))
    }
}
