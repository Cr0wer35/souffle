import Foundation

/// Les pages du site public que l'app ouvre, à l'adresse de la bêta. Elle est aussi écrite dans `apps/web/astro.config.mjs`
/// et `apps/web/scripts/links.mjs` : les trois changent ensemble.
enum SouffleSite {
    static let terms = URL(string: "https://souffle.mathis-fumel.fr/conditions")!
    static let privacy = URL(string: "https://souffle.mathis-fumel.fr/confidentialite")!
}
