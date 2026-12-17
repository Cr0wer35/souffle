import Foundation
import SouffleCore
import SwiftUI

/// Réglages › Avancé : l'ouverture avec le Mac, les permissions, et la version.
struct AdvancedSettings: View {
    let model: HomeModel

    var body: some View {
        VStack(alignment: .leading, spacing: PaneLayout.sectionSpacing) {
            RowGroup {
                openAtLogin
                RowDivider()
                permissions
            }
            about
        }
    }

    @ViewBuilder
    private var openAtLogin: some View {
        let launch = model.launchAtLogin
        let title = "Ouvrir Souffle au démarrage du Mac"
        Group {
            if launch.status == .needsApproval {
                SettingRow(title: title, detail: "macOS attend votre accord.") {
                    Button("Ouvrir Réglages Système…", action: LaunchAtLogin.openSystemSettings)
                        .buttonStyle(SecondaryButtonStyle(size: .row))
                }
            } else {
                // Passer la fonction sans accolades fait planter le compilateur Swift 6.3.3 (celui de la CI).
                SettingToggle(title: title, isOn: Binding(get: { launch.status == .on }, set: { launch.set($0) }))
            }
        }
        // Changé dans Réglages Système : relu au retour dans Souffle.
        .onAppear(perform: launch.refresh)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in launch.refresh() }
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
