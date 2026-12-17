import AppKit
import CoreText
import SwiftUI

/// Les deux polices de Souffle, embarquées dans Resources/Fonts (licence OFL) :
/// - Inter 4 (variable) pour le texte de l'interface, très lisible en petit ;
/// - Bricolage Grotesque (variable, dessinée par Mathieu Triay) pour les titres, les grands chiffres et le logotype
///   (choix de Mathis, 2026-12-12).
/// Si l'une manque au bundle, on retombe sur la police système sans rien casser.
enum AppFont {
    /// Enregistre les polices du bundle pour ce processus. À appeler une fois au lancement.
    static func registerBundledFonts() {
        guard let urls = Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: "Fonts") else { return }
        CTFontManagerRegisterFontURLs(urls as CFArray, .process, true, nil)
    }

    /// Calculés une seule fois, au premier usage (après registerBundledFonts au lancement) :
    /// availableFontFamilies est coûteux.
    private static let available = Set(NSFontManager.shared.availableFontFamilies)
    /// La version variable d'Inter s'appelle « Inter Variable » ; « Inter » couvre une installation des fichiers statiques.
    private static let textFamily = ["Inter Variable", "Inter"].first(where: available.contains)
    private static let displayFamily = ["Bricolage Grotesque"].first(where: available.contains)

    static var isAvailable: Bool { textFamily != nil }

    /// Texte de l'interface.
    static func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        textFamily.map { .custom($0, size: size).weight(weight) } ?? .system(size: size, weight: weight)
    }

    /// Le même, pour un champ d'AppKit.
    static func nsFont(_ size: CGFloat, bold: Bool = false) -> NSFont {
        guard let textFamily else { return .systemFont(ofSize: size, weight: bold ? .bold : .regular) }
        let descriptor = NSFontDescriptor(fontAttributes: [
            .family: textFamily, .traits: [NSFontDescriptor.TraitKey.weight: bold ? NSFont.Weight.bold.rawValue : NSFont.Weight.regular.rawValue],
        ])
        return NSFont(descriptor: descriptor, size: size) ?? .systemFont(ofSize: size, weight: bold ? .bold : .regular)
    }

    /// Titres, grands chiffres, logotype.
    static func display(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font {
        displayFamily.map { .custom($0, size: size).weight(weight) } ?? .system(size: size, weight: weight, design: .rounded)
    }
}

extension View {
    /// Titre : Bricolage Grotesque grasse, approche resserrée de 1 % (au-delà, les titres longs collent).
    func headline(_ size: CGFloat) -> some View {
        font(AppFont.display(size)).tracking(-size * 0.01)
    }
}
