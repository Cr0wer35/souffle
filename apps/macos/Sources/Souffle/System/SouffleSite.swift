import Foundation

/// Les pages du site public que l'app ouvre, sur le domaine de Souffle. Elle est aussi écrite dans `apps/web/astro.config.mjs`
/// et `apps/web/scripts/links.mjs` : les trois changent ensemble.
enum SouffleSite {
    static let terms = URL(string: "https://trysouffle.com/conditions")!
    static let privacy = URL(string: "https://trysouffle.com/confidentialite")!
    static let download = URL(string: "https://trysouffle.com/telecharger")!
    /// `{ "version": "0.2.0" }` : l'installeur que le site donne aujourd'hui (`apps/web/src/pages/version.json.ts`).
    static let version = URL(string: "https://trysouffle.com/version.json")!
}
