import Foundation

/// Les pages du site public que l'app ouvre, sur le domaine de Souffle. Elle est aussi écrite dans `apps/web/astro.config.mjs`
/// et `apps/web/scripts/links.mjs` : les trois changent ensemble.
enum SouffleSite {
    static let terms = URL(string: "https://trysouffle.com/conditions")!
    static let privacy = URL(string: "https://trysouffle.com/confidentialite")!
}
