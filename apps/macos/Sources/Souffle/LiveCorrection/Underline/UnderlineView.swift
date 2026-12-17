import SwiftUI

/// Ce que dessine la fenêtre des soulignements : un pointillé citron sous chaque mot à corriger, ou un fond citron
/// sur chaque mot corrigé (mode sur demande). Rectangles dans le repère de la vue, origine en haut à gauche.
struct UnderlineView: View {
    enum Style {
        case underline
        case flash
    }

    private static let minLength: CGFloat = 10

    let rects: [CGRect]
    let style: Style
    let size: CGSize

    var body: some View {
        ZStack(alignment: .topLeading) {
            switch style {
            case .underline:
                Path { path in
                    for rect in rects {
                        // Un mot d'une lettre (« a ») garde un pointillé visible : au moins `minLength`, centré.
                        let length = max(rect.width - 2, Self.minLength)
                        path.move(to: CGPoint(x: rect.midX - length / 2, y: rect.maxY + 1))
                        path.addLine(to: CGPoint(x: rect.midX + length / 2, y: rect.maxY + 1))
                    }
                }
                .stroke(Theme.lime500, style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [0.01, 4]))
            case .flash:
                ForEach(rects.indices, id: \.self) { index in
                    let rect = rects[index]
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Theme.lime300.opacity(0.45))
                        .frame(width: rect.width + 4, height: rect.height)
                        .offset(x: rect.minX - 2, y: rect.minY)
                }
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }
}
