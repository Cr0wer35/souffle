import SwiftUI

/// La mascotte en petit dans la pastille, dessinée à chaque image pour suivre la voix sans retard :
/// à l'écoute, sa bouche s'ouvre avec la voix ; pendant la mise en forme, elle regarde de côté et d'autre ;
/// une fois le texte collé, elle saute, les yeux rieurs, et une coche se trace sur elle : c'est elle, la confirmation.
/// Avec « Réduire les animations », elle reste immobile (la coche est là d'emblée).
struct PillMascot: View {
    let model: PillModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let size = CGSize(width: 18, height: 32)

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { _ in
            let time = PillModel.now
            Canvas { canvas, size in
                draw(in: &canvas, size: size, time: reduceMotion ? 0 : time)
            }
            .frame(width: Self.size.width, height: Self.size.height)
        }
        .accessibilityHidden(true)
    }

    private func draw(in canvas: inout GraphicsContext, size: CGSize, time: Double) {
        let pose = Pose(phase: model.phase, level: Double(model.displayLevel(at: time)),
                        sinceInserted: time - model.insertedAt, time: time, still: reduceMotion)
        canvas.translateBy(x: 0, y: -pose.hop)

        // Le corps : la capsule citron, un peu plus large et plus courte quand elle parle fort.
        let width = size.width * (1 + 0.08 * pose.mouth)
        let height = size.height * (1 - 0.05 * pose.mouth)
        let body = CGRect(x: (size.width - width) / 2, y: size.height - height, width: width, height: height)
        canvas.fill(Path(roundedRect: body, cornerRadius: width / 2), with: .color(Theme.lime400))

        // Les yeux, à un tiers du haut ; décalés quand elle regarde de côté.
        let eyeY = body.minY + height * 0.32
        for side in [-1.0, 1.0] {
            let center = CGPoint(x: size.width / 2 + side * 3.2 + pose.look, y: eyeY)
            if pose.happy {
                var arc = Path()
                arc.move(to: CGPoint(x: center.x - 1.6, y: center.y + 0.8))
                arc.addLine(to: CGPoint(x: center.x, y: center.y - 0.8))
                arc.addLine(to: CGPoint(x: center.x + 1.6, y: center.y + 0.8))
                canvas.stroke(arc, with: .color(Theme.ink), style: StrokeStyle(lineWidth: 1.3, lineCap: .round, lineJoin: .round))
            } else {
                let eye = CGRect(x: center.x - 1.3, y: center.y - 1.8 * pose.blink, width: 2.6, height: 3.6 * pose.blink)
                canvas.fill(Path(ellipseIn: eye), with: .color(Theme.ink))
            }
        }

        // Collé : une coche sombre se trace sur le ventre, à la place de la bouche.
        if pose.check > 0 {
            var check = Path()
            let base = CGPoint(x: size.width / 2, y: body.minY + height * 0.66)
            check.move(to: CGPoint(x: base.x - 4.2, y: base.y))
            check.addLine(to: CGPoint(x: base.x - 1.2, y: base.y + 3))
            check.addLine(to: CGPoint(x: base.x + 4.4, y: base.y - 3.4))
            canvas.stroke(check.trimmedPath(from: 0, to: pose.check), with: .color(Theme.ink),
                          style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
            return
        }

        // La bouche : un petit trait au repos, un ovale qui s'ouvre avec la voix.
        let mouthCenter = CGPoint(x: size.width / 2 + pose.look * 0.5, y: eyeY + 5.5)
        let open = max(0.6, 4 * pose.mouth)
        let mouth = CGRect(x: mouthCenter.x - 1.8, y: mouthCenter.y - open / 2, width: 3.6, height: open)
        canvas.fill(Path(ellipseIn: mouth), with: .color(Theme.ink))
    }
}

/// Ce que fait la mascotte à un instant donné, d'après la phase de la pastille.
private struct Pose {
    var mouth = 0.0
    var look = 0.0
    var hop = 0.0
    var blink = 1.0
    var happy = false
    /// Avancée du tracé de la coche, de 0 à 1.
    var check = 0.0

    init(phase: PillModel.Phase, level: Double, sinceInserted: Double, time: Double, still: Bool) {
        switch phase {
        case .listening:
            mouth = still ? 0 : min(1, level * 1.4)
        case .processing:
            look = still ? 0 : 1.6 * sin(time * 3.2)
        case .inserted:
            happy = true
            // Un saut de 0,45 s : monte, retombe, petit rebond.
            let t = sinceInserted
            hop = still || t > 0.45 ? 0 : 6 * sin(.pi * min(1, t / 0.45))
            // La coche se trace pendant le saut (0,1 à 0,4 s).
            check = still ? 1 : min(1, max(0, (t - 0.1) / 0.3))
        case .hidden, .warning:
            break
        }
        // Un clignement toutes les 3,2 s, sauf quand elle est heureuse.
        if !happy, !still, time.truncatingRemainder(dividingBy: 3.2) < 0.12 { blink = 0.15 }
    }
}
