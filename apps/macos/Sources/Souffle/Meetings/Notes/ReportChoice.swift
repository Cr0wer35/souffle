import Observation
import SouffleCore

/// Le compte rendu que l'utilisateur veut pour ses prochaines réunions, et ses consignes. Le même objet pour les Réglages
/// et le menu d'une réunion.
@MainActor
@Observable
final class ReportChoice {
    var style: ReportStyle { didSet { save(self) } }
    var instructions: String {
        didSet {
            if instructions.count > ReportRecipe.longestInstructions { instructions = String(instructions.prefix(ReportRecipe.longestInstructions)) }
            save(self)
        }
    }
    @ObservationIgnored private let save: (ReportChoice) -> Void

    init(style: ReportStyle, instructions: String, save: @escaping (ReportChoice) -> Void = { _ in }) {
        (self.style, self.instructions, self.save) = (style, instructions, save)
    }

    static func stored() -> ReportChoice {
        ReportChoice(style: Preferences.reportStyle, instructions: Preferences.reportInstructions) {
            Preferences.reportStyle = $0.style
            Preferences.reportInstructions = $0.instructions
        }
    }

    /// Choisi sans un mot, « À ma façon » s'écrit comme le style standard.
    func recipe(for style: ReportStyle) -> ReportRecipe {
        ReportRecipe(style, instructions: instructions)
    }

    var recipe: ReportRecipe { recipe(for: style) }
}
