import Foundation
import SouffleCore
import SwiftUI

/// Réglages › Avancé : la recherche partout, les permissions, ses propres clés, et la version.
struct AdvancedSettings: View {
    @Bindable var model: HomeModel
    @Bindable var keys: APIKeysForm

    var body: some View {
        VStack(alignment: .leading, spacing: PaneLayout.sectionSpacing) {
            RowGroup {
                search
                RowDivider()
                permissions
            }
            TitledSection("Vos propres clés") { ownKeys }
            about
        }
    }

    @ViewBuilder private var search: some View {
        SettingRow(title: "Recherche partout",
                   detail: "Ouvre la recherche depuis n’importe quelle app. Tant que Souffle tourne, les autres apps ne reçoivent plus ce raccourci.") {
            HStack(spacing: 8) {
                ForEach(SearchShortcut.allCases, id: \.self) { shortcut in
                    KeyChoice(label: shortcut.label, selected: model.searchShortcut == shortcut) { model.searchShortcut = shortcut }
                }
            }
        }
        if model.searchShortcutRefused {
            SettingWarning(message: "\(model.searchShortcut.label) est déjà pris par une autre app, ou par la correction\u{00A0}: la recherche ne s’ouvre pas avec. Choisissez-en un autre.")
        }
    }

    private var permissions: some View {
        let granted = Permissions.isAccessibilityTrusted
        return SettingRow(title: granted ? "Micro et Accessibilité réglés" : "Accessibilité requise",
                          detail: granted ? nil : "Souffle en a besoin pour écrire dans vos apps.") {
            HStack(spacing: 12) {
                Circle().fill(granted ? Theme.lime600 : StatusColors.amber).frame(width: 8, height: 8)
                if !granted {
                    Button("Terminer la configuration…", action: model.openOnboarding)
                        .buttonStyle(SecondaryButtonStyle(size: .row))
                }
            }
        }
    }

    /// ElevenLabs et Anthropic en direct, à la place du compte Souffle.
    private var ownKeys: some View {
        VStack(alignment: .leading, spacing: 12) {
            RowGroup {
                SettingRow(title: "Utiliser mes propres clés", detail: ownKeysDetail) {
                    if keys.areInUse {
                        Button("Retirer mes clés…") { keys.confirmsRemoval = true }
                            .buttonStyle(SecondaryButtonStyle(size: .row))
                    }
                }
            }
            OwnKeysForm(keys: keys)
        }
        .confirmationDialog("Retirer vos clés de ce Mac\u{00A0}?", isPresented: $keys.confirmsRemoval) {
            Button("Retirer mes clés", role: .destructive, action: keys.remove)
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("\(model.offersAccount ? "Souffle passera par votre compte Souffle, s’il est connecté." : "Vous ne pourrez plus dicter tant que vous n’en aurez pas remis.") Vos clés restent valables chez ElevenLabs et Anthropic.")
        }
    }

    private var ownKeysDetail: String {
        if keys.areInUse {
            return "Vos clés sont utilisées\u{00A0}: Souffle parle directement à ElevenLabs et Anthropic, qui vous facturent. Rien de ce que vous dictez ne passe par nos serveurs."
        }
        let needed = "Avec un compte ElevenLabs et un compte Anthropic, qui vous facturent directement."
        return model.offersAccount ? needed + " Sans elles, Souffle utilise votre compte Souffle." : needed
    }

    /// La version, et d'où vient Souffle.
    private var about: some View {
        HStack {
            Text("Souffle \(Self.version)").font(AppFont.font(13)).foregroundStyle(Theme.secondaryText)
            Spacer()
            MadeInFranceBadge()
        }
    }

    private static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }
}
