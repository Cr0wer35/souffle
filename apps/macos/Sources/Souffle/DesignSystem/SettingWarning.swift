import SwiftUI

/// Un avertissement sous un réglage, en orange : ce que Souffle ne peut pas régler seul, et où le régler.
struct SettingWarning: View {
    let message: String
    var button: (title: String, action: () -> Void)?
    private(set) var standsAlone = false

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            LineIconView(icon: .warning, size: 18, weight: 2.1).foregroundStyle(StatusColors.amberText)
            Text(message)
                .font(AppFont.font(13)).foregroundStyle(StatusColors.amberText)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if let button { Button(button.title, action: button.action).buttonStyle(SecondaryButtonStyle(size: .row)) }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 12).fill(StatusColors.amberSoft))
        .padding(.horizontal, standsAlone ? 0 : RowDivider.inset).padding(.bottom, standsAlone ? 0 : 14)
    }

    /// Hors d'une carte de réglages : sans les marges qui l'alignent sur ses lignes.
    var standingAlone: SettingWarning {
        var copy = self
        copy.standsAlone = true
        return copy
    }
}

extension SettingWarning {
    /// fn choisie pour dicter alors que macOS s'en sert aussi (`MacKeyboardConflicts.globeKeyHasAction`).
    static var globeKey: SettingWarning {
        SettingWarning(message: "fn ouvre aussi un panneau de macOS (emoji ou langue). Réglez «\u{00A0}Appuyer sur la touche 🌐\u{00A0}» sur «\u{00A0}Ne rien faire\u{00A0}», ou choisissez ⌥\u{00A0}droite.",
                       button: ("Ouvrir les réglages Clavier", MacKeyboardConflicts.openKeyboardSettings))
    }

    /// La Dictée de macOS part avec la touche choisie (`MacKeyboardConflicts.macDictationStarts`).
    static var macDictation: SettingWarning {
        SettingWarning(message: "Votre Mac a sa propre dictée, sur cette même touche. Pour qu’elle ne s’ouvre pas en même temps que Souffle, changez son raccourci : Clavier, puis Dictée.",
                       button: ("Ouvrir les réglages Clavier", MacKeyboardConflicts.openKeyboardSettings))
    }
}
