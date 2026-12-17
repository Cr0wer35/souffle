import SouffleCore
import SwiftUI

/// Un style de compte rendu en miniature : ses lignes, la marque citron là où est un titre.
struct ReportStylePicture: View {
    let style: ReportStyle

    private static let gray = Color(hex: 0xC4C8BD)

    /// Largeur de chaque ligne, de 0 à 1, et si c'est un titre.
    private var lines: [(width: CGFloat, isTitle: Bool)] {
        switch style {
        case .standard: [(0.9, false), (0.7, false), (0.4, true), (0.8, false), (0.6, false)]
        case .short: [(0.85, true), (0.6, false)]
        case .detailed: [(0.9, false), (0.95, false), (0.8, false), (0.4, true), (0.95, false), (0.85, false)]
        case .custom: []
        }
    }

    var body: some View {
        Group {
            if style == .custom {
                LineIconView(icon: .pen, size: 22).foregroundStyle(Theme.lime950).frame(maxWidth: .infinity)
            } else {
                GeometryReader { proxy in
                    VStack(alignment: .leading, spacing: 4.5) {
                        ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                            Capsule().fill(line.isTitle ? Theme.lime400 : Self.gray).frame(width: proxy.size.width * line.width, height: 4)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 10)
            }
        }
        .frame(height: 58)
        .background(RoundedRectangle(cornerRadius: 10).fill(style == .custom ? Theme.lime100 : Theme.surface))
        .accessibilityHidden(true)
    }
}

extension ReportStyle {
    var title: String {
        switch self {
        case .standard: "Standard"
        case .short: "Court"
        case .detailed: "Détaillé"
        case .custom: "À ma façon"
        }
    }
}
