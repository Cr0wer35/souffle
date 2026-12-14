import SwiftUI

/// Les petites icônes de Souffle, au trait, sur la grille de 24 points des icônes animées de la barre latérale. Elles
/// prennent la couleur du texte autour. À utiliser à la place des symboles de macOS.
enum LineIcon: CaseIterable {
    case report, pen, voice, bubble, mail
    case copy, check, close, trash, more, retry
    case arrowUp, arrowDown, back, forward
    case pause, play, stop, record, minus

    /// Pleines : un geste d'enregistrement se reconnaît à sa forme, pas à son contour.
    fileprivate var isFilled: Bool {
        switch self {
        case .play, .stop, .record: true
        default: false
        }
    }

    fileprivate var path: Path {
        Path { path in
            switch self {
            case .report:
                path.trace([(6, 3), (14, 3), (19, 8), (19, 21), (6, 21)], closed: true)
                path.trace([(9.5, 12), (15.5, 12)])
                path.trace([(9.5, 16), (15.5, 16)])
            case .pen:
                path.trace([(4, 20), (5, 15.5), (15.5, 5), (19, 8.5), (8.5, 19)], closed: true)
                path.trace([(13, 7.5), (16.5, 11)])
            case .voice:
                for (x, half) in [(4.0, 2.0), (8, 5), (12, 8), (16, 5), (20, 2)] { path.trace([(x, 12 - half), (x, 12 + half)]) }
            case .bubble:
                path.addRoundedRect(in: CGRect(x: 3, y: 4.5, width: 18, height: 13), cornerSize: CGSize(width: 3.5, height: 3.5))
                path.trace([(7.5, 17.5), (7.5, 21), (12, 17.5)])
            case .mail:
                path.addRoundedRect(in: CGRect(x: 3, y: 5.5, width: 18, height: 13), cornerSize: CGSize(width: 2.5, height: 2.5))
                path.trace([(4, 7.5), (12, 13.5), (20, 7.5)])
            case .copy:
                path.addRoundedRect(in: CGRect(x: 9, y: 8, width: 11, height: 13), cornerSize: CGSize(width: 2.5, height: 2.5))
                path.trace([(5.5, 16), (4, 16), (4, 3), (15, 3), (15, 4.5)])
            case .check: path.trace([(5, 12.5), (10, 17.5), (19, 7)])
            case .close:
                path.trace([(6, 6), (18, 18)])
                path.trace([(18, 6), (6, 18)])
            case .trash:
                path.trace([(4.5, 7), (19.5, 7)])
                path.trace([(9.5, 7), (9.5, 4), (14.5, 4), (14.5, 7)])
                path.trace([(6.5, 7), (7.5, 20.5), (16.5, 20.5), (17.5, 7)])
            case .more:
                for x in [5.0, 12, 19] { path.trace([(x, 12), (x + 0.01, 12)]) }
            case .retry:
                path.addArc(center: CGPoint(x: 12, y: 12), radius: 8, startAngle: .degrees(-25), endAngle: .degrees(40), clockwise: true)
                path.trace([(20, 4), (20, 9), (15, 9)])
            case .arrowUp:
                path.trace([(12, 19), (12, 5)])
                path.trace([(6, 11), (12, 5), (18, 11)])
            case .arrowDown:
                path.trace([(12, 5), (12, 19)])
                path.trace([(6, 13), (12, 19), (18, 13)])
            case .back: path.trace([(15, 5.5), (8.5, 12), (15, 18.5)])
            case .forward: path.trace([(9, 5.5), (15.5, 12), (9, 18.5)])
            case .pause:
                path.trace([(8.5, 6), (8.5, 18)])
                path.trace([(15.5, 6), (15.5, 18)])
            case .play: path.trace([(8, 5.5), (18.5, 12), (8, 18.5)], closed: true)
            case .stop: path.addRoundedRect(in: CGRect(x: 5.5, y: 5.5, width: 13, height: 13), cornerSize: CGSize(width: 3, height: 3))
            case .record: path.addEllipse(in: CGRect(x: 5.5, y: 5.5, width: 13, height: 13))
            case .minus: path.trace([(6, 12), (18, 12)])
            }
        }
    }
}

struct LineIconView: View {
    let icon: LineIcon
    var size: CGFloat = 16
    /// Épaisseur du trait sur la grille de 24 points.
    var weight: CGFloat = 1.9

    var body: some View {
        let scale = size / 24
        let path = icon.path.applying(CGAffineTransform(scaleX: scale, y: scale))
        ZStack {
            if icon.isFilled { path.fill() }
            path.stroke(style: StrokeStyle(lineWidth: weight * scale, lineCap: .round, lineJoin: .round))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

private extension Path {
    mutating func trace(_ points: [(Double, Double)], closed: Bool = false) {
        addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
        if closed { closeSubpath() }
    }
}
