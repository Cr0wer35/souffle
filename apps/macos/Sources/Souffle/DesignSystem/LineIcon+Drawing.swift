import SwiftUI

/// Le tracé de chaque icône, sur la grille de 24 points.
extension LineIcon {
    var path: Path {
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
                path.rounded(3, 4.5, 18, 13, 3.5)
                path.trace([(7.5, 17.5), (7.5, 21), (12, 17.5)])
            case .mail:
                path.rounded(3, 5.5, 18, 13, 2.5)
                path.trace([(4, 7.5), (12, 13.5), (20, 7.5)])
            case .copy:
                path.rounded(9, 8, 11, 13, 2.5)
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
                for x in [5.0, 12, 19] { path.dot(x, 12) }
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
            case .down: path.trace([(5.5, 9), (12, 15.5), (18.5, 9)])
            case .sliders:
                path.trace([(3.5, 8), (12.5, 8)])
                path.trace([(18, 8), (20.5, 8)])
                path.circle(15.2, 8, 2.7)
                path.trace([(3.5, 16), (6, 16)])
                path.trace([(11.5, 16), (20.5, 16)])
                path.circle(8.8, 16, 2.7)
            case .pin:
                path.trace([(8.5, 3.5), (15.5, 3.5)])
                path.trace([(9.5, 3.5), (9.5, 10), (6.5, 14), (17.5, 14), (14.5, 10), (14.5, 3.5)])
                path.trace([(12, 14), (12, 20.5)])
            case .pause:
                path.trace([(8.5, 6), (8.5, 18)])
                path.trace([(15.5, 6), (15.5, 18)])
            case .play: path.trace([(8, 5.5), (18.5, 12), (8, 18.5)], closed: true)
            case .stop: path.rounded(5.5, 5.5, 13, 13, 3)
            case .record: path.circle(12, 12, 6.5)
            case .minus: path.trace([(6, 12), (18, 12)])
            case .bold:
                path.move(to: CGPoint(x: 7, y: 12))
                path.addLine(to: CGPoint(x: 12.5, y: 12))
                path.addArc(center: CGPoint(x: 12.5, y: 8), radius: 4, startAngle: .degrees(90), endAngle: .degrees(-90), clockwise: true)
                path.addLine(to: CGPoint(x: 7, y: 4))
                path.addLine(to: CGPoint(x: 7, y: 20))
                path.addLine(to: CGPoint(x: 13.5, y: 20))
                path.addArc(center: CGPoint(x: 13.5, y: 16), radius: 4, startAngle: .degrees(90), endAngle: .degrees(-90), clockwise: true)
            case .italic:
                path.trace([(10.5, 4.5), (17.5, 4.5)])
                path.trace([(6.5, 19.5), (13.5, 19.5)])
                path.trace([(14, 4.5), (10, 19.5)])
            case .bullets:
                for y in [6.0, 12, 18] {
                    path.dot(4.5, y)
                    path.trace([(9.5, y), (20.5, y)])
                }
            case .numbers:
                path.trace([(3.5, 4.5), (5, 3.5), (5, 9)])
                path.trace([(3.2, 15.6), (4.8, 14.6), (6.2, 15.8), (3.2, 20.2), (6.4, 20.2)])
                path.trace([(10.5, 6.5), (20.5, 6.5)])
                path.trace([(10.5, 17.5), (20.5, 17.5)])
            case .checklist:
                path.trace([(3.2, 6.2), (5, 8), (8, 4.2)])
                path.rounded(3.2, 14, 5, 5, 1.2)
                path.trace([(12, 6.5), (20.5, 6.5)])
                path.trace([(12, 16.5), (20.5, 16.5)])
            case .text:
                path.trace([(4, 6), (20, 6)])
                path.trace([(4, 12), (20, 12)])
                path.trace([(4, 18), (13, 18)])
            case .feather:
                path.move(to: CGPoint(x: 7, y: 17))
                path.addQuadCurve(to: CGPoint(x: 20, y: 4), control: CGPoint(x: 5.5, y: 5.5))
                path.addQuadCurve(to: CGPoint(x: 7, y: 17), control: CGPoint(x: 18.5, y: 18))
                path.trace([(4, 20), (14, 10)])
            case .microphone:
                path.rounded(9, 3, 6, 11, 3)
                path.arc(12, 11, 6.5, from: 0, to: 180)
                path.trace([(12, 17.5), (12, 21)])
                path.trace([(8.5, 21), (15.5, 21)])
            case .speaker:
                path.trace([(3.5, 9.5), (7.5, 9.5), (12, 5.5), (12, 18.5), (7.5, 14.5), (3.5, 14.5)], closed: true)
                path.arc(12.5, 12, 4, from: -42, to: 42)
                path.arc(12.5, 12, 8, from: -42, to: 42)
            case .cursor:
                path.trace([(12, 4), (12, 20)])
                path.trace([(8.5, 4), (15.5, 4)])
                path.trace([(8.5, 20), (15.5, 20)])
            case .code:
                path.trace([(8, 7), (3, 12), (8, 17)])
                path.trace([(16, 7), (21, 12), (16, 17)])
                path.trace([(13.5, 5), (10.5, 19)])
            case .grid:
                for (x, y) in [(4.0, 4.0), (13.5, 4), (4, 13.5), (13.5, 13.5)] { path.rounded(x, y, 6.5, 6.5, 1.8) }
            case .person:
                path.circle(12, 8, 4)
                path.arc(12, 20.5, 7.5, from: 180, to: 360)
            case .people:
                path.circle(9, 8.5, 3.5)
                path.arc(9, 20, 6.2, from: 180, to: 360)
                path.arc(15, 8.5, 3.5, from: -80, to: 80)
                path.arc(15, 20, 6.2, from: -62, to: 0)
            case .key:
                path.circle(8, 16, 4.5)
                path.trace([(11.2, 12.8), (20, 4)])
                path.trace([(16.5, 7.5), (19.5, 10.5)])
            case .lock:
                path.rounded(5, 10.5, 14, 10, 3)
                path.move(to: CGPoint(x: 8, y: 10.5))
                path.addLine(to: CGPoint(x: 8, y: 7.5))
                path.addArc(center: CGPoint(x: 12, y: 7.5), radius: 4, startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
                path.addLine(to: CGPoint(x: 16, y: 10.5))
            case .server:
                path.rounded(3.5, 4, 17, 7, 2.2)
                path.rounded(3.5, 13, 17, 7, 2.2)
                path.dot(7.5, 7.5)
                path.dot(7.5, 16.5)
            case .map:
                path.trace([(3.5, 6), (9, 4), (15, 6), (20.5, 4), (20.5, 18), (15, 20), (9, 18), (3.5, 20)], closed: true)
                path.trace([(9, 4), (9, 18)])
                path.trace([(15, 6), (15, 20)])
            case .clipboard:
                path.rounded(5, 5, 14, 16, 2.5)
                path.rounded(9, 3, 6, 4, 1.4)
            case .search:
                path.circle(10.5, 10.5, 6.5)
                path.trace([(15.3, 15.3), (20.5, 20.5)])
            case .wand:
                path.trace([(4, 20), (14.5, 9.5)])
                path.trace([(17.5, 2.5), (17.5, 4.5)])
                path.trace([(21.5, 6.5), (19.5, 6.5)])
                path.trace([(17.5, 10.5), (17.5, 12)])
                path.trace([(12, 6.5), (13.5, 6.5)])
            case .sidebar:
                path.rounded(3, 4.5, 18, 15, 3)
                path.trace([(9.5, 4.5), (9.5, 19.5)])
            case .arrowRight:
                path.trace([(5, 12), (19, 12)])
                path.trace([(13, 6), (19, 12), (13, 18)])
            case .goTo:
                path.trace([(5, 5), (5, 14), (19, 14)])
                path.trace([(14, 9), (19, 14), (14, 19)])
            case .clock:
                path.circle(12, 12, 8.5)
                path.trace([(12, 7.5), (12, 12), (15, 14)])
            case .hourglass:
                path.trace([(6, 3.5), (18, 3.5)])
                path.trace([(6, 20.5), (18, 20.5)])
                path.trace([(7.5, 3.5), (7.5, 7), (12, 12), (16.5, 7), (16.5, 3.5)])
                path.trace([(7.5, 20.5), (7.5, 17), (12, 12), (16.5, 17), (16.5, 20.5)])
            case .sunrise:
                path.trace([(3, 18.5), (21, 18.5)])
                path.arc(12, 18.5, 5, from: 180, to: 360)
                path.trace([(12, 6), (12, 9)])
                path.trace([(4.5, 10.5), (6.5, 12.5)])
                path.trace([(19.5, 10.5), (17.5, 12.5)])
            case .wind:
                path.move(to: CGPoint(x: 3, y: 9.5))
                path.addLine(to: CGPoint(x: 13, y: 9.5))
                path.addArc(center: CGPoint(x: 13, y: 6.5), radius: 3, startAngle: .degrees(90), endAngle: .degrees(-170), clockwise: true)
                path.move(to: CGPoint(x: 3, y: 14))
                path.addLine(to: CGPoint(x: 17, y: 14))
                path.addArc(center: CGPoint(x: 17, y: 17), radius: 3, startAngle: .degrees(-90), endAngle: .degrees(170), clockwise: false)
            case .repeat:
                path.trace([(4.5, 11.5), (4.5, 7.5), (19, 7.5)])
                path.trace([(16, 4.5), (19, 7.5), (16, 10.5)])
                path.trace([(19.5, 12.5), (19.5, 16.5), (5, 16.5)])
                path.trace([(8, 13.5), (5, 16.5), (8, 19.5)])
            case .warning:
                path.trace([(12, 4), (21, 19.5), (3, 19.5)], closed: true)
                path.trace([(12, 10), (12, 13.5)])
                path.dot(12, 16.5)
            case .exclamation:
                path.trace([(12, 5), (12, 13.5)])
                path.dot(12, 18.5)
            case .offline:
                path.arc(12, 18.5, 12, from: 225, to: 315)
                path.arc(12, 18.5, 6.5, from: 225, to: 315)
                path.dot(12, 18.5)
                path.trace([(4.5, 3.5), (19.5, 21)])
            }
        }
    }
}

private extension Path {
    mutating func trace(_ points: [(Double, Double)], closed: Bool = false) {
        addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
        if closed { closeSubpath() }
    }

    /// Un trait sans longueur : ses bouts ronds en font un point.
    mutating func dot(_ x: Double, _ y: Double) { trace([(x, y), (x + 0.01, y)]) }

    mutating func circle(_ x: Double, _ y: Double, _ radius: Double) {
        addEllipse(in: CGRect(x: x - radius, y: y - radius, width: 2 * radius, height: 2 * radius))
    }

    mutating func rounded(_ x: Double, _ y: Double, _ width: Double, _ height: Double, _ radius: Double) {
        addRoundedRect(in: CGRect(x: x, y: y, width: width, height: height), cornerSize: CGSize(width: radius, height: radius))
    }

    /// En degrés, dans le sens des aiguilles d'une montre depuis la droite.
    mutating func arc(_ x: Double, _ y: Double, _ radius: Double, from start: Double, to end: Double) {
        let angle = start * .pi / 180
        move(to: CGPoint(x: x + radius * cos(angle), y: y + radius * sin(angle)))
        addArc(center: CGPoint(x: x, y: y), radius: radius, startAngle: .degrees(start), endAngle: .degrees(end), clockwise: false)
    }
}
