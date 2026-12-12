import AppKit
import CoreText
import SwiftUI

/// Police de l'interface : Inter, comme dans les maquettes, embarquée dans Resources/Fonts.
/// Si elle est absente du bundle, on retombe sur la police système sans rien casser.
enum AppFont {
    private static let family = "Inter"

    /// Enregistre les polices du bundle pour ce processus. À appeler une fois au lancement.
    static func registerBundledFonts() {
        guard let urls = Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: "Fonts") else { return }
        CTFontManagerRegisterFontURLs(urls as CFArray, .process, true, nil)
    }

    /// Calculé une seule fois, au premier usage (après registerBundledFonts au lancement) :
    /// availableFontFamilies est coûteux et était appelé à chaque texte affiché.
    static let isAvailable: Bool = NSFontManager.shared.availableFontFamilies.contains(family)

    static func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        isAvailable ? .custom(family, size: size).weight(weight) : .system(size: size, weight: weight)
    }
}

extension View {
    /// Titre façon maquette : gras, approche resserrée de 3 %.
    func headline(_ size: CGFloat) -> some View {
        font(AppFont.font(size, .bold)).tracking(-size * 0.03)
    }
}
