import SwiftUI

/// Défile dans l'app ; dans le rendu des écrans en PNG, montre le contenu à plat, car ImageRenderer ne dessine
/// pas le contenu d'une ScrollView.
struct ScrollIfLive<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.rendersStillAnimations) private var rendersStill

    var body: some View {
        if rendersStill {
            // Le haut du contenu, comme à l'ouverture de l'onglet ; la suite est coupée.
            GeometryReader { proxy in
                content.frame(width: proxy.size.width, alignment: .top)
            }
            .clipped()
        } else {
            ScrollView { content }.scrollIndicators(.automatic)
        }
    }
}
