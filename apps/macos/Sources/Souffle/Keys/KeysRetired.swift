import Observation
import SouffleCore
import SwiftUI

/// Où en est la question posée à qui avait ses deux clés : tant qu'elle attend, `Credentials.access` ne donne rien.
@MainActor
@Observable
final class KeysRetirement {
    enum Keys { case kept, erased, notErased }

    private(set) var isAsked = false
    /// Nil quand il n'y a rien à effacer ni à en dire.
    private(set) var keys: Keys?
    var confirmsErasing = false

    /// Relu chaque seconde avec le reste de la configuration : n'affecte que ce qui change.
    func refresh() {
        let asked = Credentials.awaitsKeysAnswer
        if asked != isAsked { isAsked = asked }
        if keys == nil, Credentials.holdsKeys { keys = .kept }
    }

    func accept() {
        Preferences.keysAnswer = .accepted
        isAsked = false
    }

    /// Après confirmation. Effacer n'est pas accepter : la question reste posée.
    func erase() {
        if Preferences.keysAnswer == nil { Preferences.keysAnswer = .owed }
        keys = Credentials.eraseKeys() ? .erased : .notErased
    }

    /// Pour le rendu des écrans, sans lire le Trousseau.
    func showForRendering(_ keys: Keys?) {
        (isAsked, self.keys) = (keys != nil, keys)
    }
}

/// À la place de l'étape du compte, une fois : ce qui change pour qui dictait avec ses clés, avant que rien ne parte.
struct KeysRetired: View {
    @Bindable var retirement: KeysRetirement
    let accept: () -> Void
    let later: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            AnimationView(animation: .mascotIdle).frame(width: 96, height: 96).padding(.leading, -14)
            StepHeader(title: "Vos clés ne servent plus",
                       text: "Vos textes passent maintenant par notre serveur, qui ne les garde pas, puis par Anthropic. Votre voix va toujours directement chez ElevenLabs. Les limites de votre formule s’appliquent.")
            HStack(spacing: 12) {
                Button("Continuer avec mon compte", action: accept).buttonStyle(PrimaryButtonStyle())
                Button("Pas maintenant", action: later).buttonStyle(SecondaryButtonStyle())
            }
            erasing
        }
        .confirmationDialog("Effacer vos clés de ce Mac\u{00A0}?", isPresented: $retirement.confirmsErasing) {
            Button("Effacer mes clés", role: .destructive, action: retirement.erase)
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Elles restent valables chez ElevenLabs et Anthropic.")
        }
    }

    @ViewBuilder
    private var erasing: some View {
        switch retirement.keys {
        case nil: EmptyView()
        case .erased:
            Text("Clés effacées de ce Mac.").font(AppFont.font(13)).foregroundStyle(Theme.secondaryText)
        case .kept, .notErased:
            Button("Effacer mes clés de ce Mac") { retirement.confirmsErasing = true }
                .buttonStyle(.plain)
                .font(AppFont.font(13, .medium)).foregroundStyle(Theme.lime700)
            if retirement.keys == .notErased {
                Text("Impossible d’effacer les clés du Trousseau. Réessayez.")
                    .font(AppFont.font(13)).foregroundStyle(StatusColors.amberText)
            }
        }
    }
}
