import AppKit
import CoreText
import SwiftUI

/// Police de l'interface : Inter 4 (variable, toutes graisses), comme dans les maquettes, embarquée dans
/// Resources/Fonts. Si elle est absente du bundle, on retombe sur la police système sans rien casser.
enum AppFont {
    /// La version variable s'appelle « Inter Variable » ; « Inter » couvre une installation des fichiers statiques.
    private static let families = ["Inter Variable", "Inter"]

    /// Enregistre les polices du bundle pour ce processus. À appeler une fois au lancement.
    static func registerBundledFonts() {
        guard let urls = Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: "Fonts") else { return }
        CTFontManagerRegisterFontURLs(urls as CFArray, .process, true, nil)
    }

    /// Calculé une seule fois, au premier usage (après registerBundledFonts au lancement) :
    /// availableFontFamilies est coûteux et était appelé à chaque texte affiché.
    private static let family: String? = {
        let available = Set(NSFontManager.shared.availableFontFamilies)
        return families.first(where: available.contains)
    }()

    static var isAvailable: Bool { family != nil }

    static func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        family.map { .custom($0, size: size).weight(weight) } ?? .system(size: size, weight: weight)
    }
}

extension View {
    /// Titre façon maquette : gras, approche resserrée de 3 %.
    func headline(_ size: CGFloat) -> some View {
        font(AppFont.font(size, .bold)).tracking(-size * 0.03)
    }
}
