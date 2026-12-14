import Foundation

/// Les pages du site public que l'app ouvre. L'adresse de la bêta, comme celle de l'API (`SouffleAPIRequest.releaseBaseURL`).
enum SouffleSite {
    static let terms = URL(string: "https://souffle.mathis-fumel.fr/conditions")!
}
