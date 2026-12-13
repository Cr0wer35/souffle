import SwiftUI

/// Réglages › Avancé : utiliser ses propres clés ElevenLabs et Anthropic à la place du compte Souffle.
struct AdvancedSettingsSection: View {
    /// Où défiler quand un autre écran y renvoie (`HomeModel.openOwnKeys`).
    static let anchor = "own-keys"

    @Bindable var keys: APIKeysForm
    let offersAccount: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Avancé").font(AppFont.font(15, .semibold))
            SettingGroup {
                SettingRow(title: "Utiliser mes propres clés",
                           detail: detail) {
                    if keys.areInUse {
                        Button("Retirer mes clés…") { keys.confirmsRemoval = true }
                    }
                }
            }
            OwnKeysForm(keys: keys)
        }
        .id(Self.anchor)
        .confirmationDialog("Retirer vos clés de ce Mac\u{00A0}?", isPresented: $keys.confirmsRemoval) {
            Button("Retirer mes clés", role: .destructive, action: keys.remove)
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("\(offersAccount ? "Souffle utilisera votre compte Souffle." : "Vous ne pourrez plus dicter tant que vous n’en aurez pas remis.") Vos clés restent valables chez ElevenLabs et Anthropic.")
        }
    }

    private var detail: String {
        if keys.areInUse {
            return "Vos clés sont utilisées\u{00A0}: Souffle parle directement à ElevenLabs et Anthropic, qui vous facturent. Rien de ce que vous dictez ne passe par nos serveurs."
        }
        let needed = "Avec un compte ElevenLabs et un compte Anthropic, qui vous facturent directement."
        return offersAccount ? needed + " Sans elles, Souffle utilise votre compte Souffle." : needed
    }
}
