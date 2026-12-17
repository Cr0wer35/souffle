import Foundation
import SouffleCore

extension ScreenRenderer {
    /// Chaque partie de Plume, vide, puis Mots et Raccourcis avec des exemples.
    static func renderPlume(_ home: HomeModel, to directory: URL) throws {
        home.tab = .plume
        home.revealedTab = .plume
        for section in PlumeSection.allCases {
            home.plumeSection = section
            try write(HomeView(model: home).frame(width: HomeView.minimumSize.width, height: HomeView.minimumSize.height),
                      name: "home-plume-\(section)", to: directory)
        }
        // Avec des mots et des raccourcis d'exemple, jamais enregistrés.
        home.dictionaryWords = ["Kubernetes", "Maison Verdier", "Atelier Nord", "Claire Morel", "kick-off", "Réunion de direction du jeudi"]
        home.snippets = [Snippet(trigger: "mon LinkedIn", expansion: "linkedin.com/in/claire-morel"),
                         Snippet(trigger: "ma signature", expansion: "Claire Morel, Maison Verdier, 06 12 34 56 78")]
        for section in [PlumeSection.words, .shortcuts] {
            home.plumeSection = section
            try write(HomeView(model: home).frame(width: HomeView.minimumSize.width, height: HomeView.minimumSize.height),
                      name: "home-plume-\(section)-filled", to: directory)
        }
        (home.dictionaryWords, home.snippets) = ([], [])
        home.plumeSection = .words
    }
}
