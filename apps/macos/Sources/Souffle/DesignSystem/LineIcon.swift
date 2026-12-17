import SwiftUI

/// Les petites icônes de Souffle, au trait, sur la grille de 24 points des icônes animées de la barre latérale. Elles
/// prennent la couleur du texte autour. Jamais de symbole de macOS dans l'app (pour en ajouter une : `LineIcon+Drawing`).
enum LineIcon: String, CaseIterable {
    case report, text, pen, feather, bubble, voice, microphone, speaker, cursor, mail, code, grid
    case person, people, key, lock, server, map
    case copy, clipboard, check, close, trash, more, retry, search, wand, sidebar, sliders, pin
    case arrowUp, arrowDown, arrowRight, back, forward, down, goTo
    case pause, play, stop, record, minus
    case bold, italic, bullets, numbers, checklist
    case clock, hourglass, sunrise, wind, `repeat`
    case warning, exclamation, offline

    /// Pleines : un geste d'enregistrement se reconnaît à sa forme, pas à son contour.
    var isFilled: Bool {
        switch self {
        case .play, .stop, .record: true
        default: false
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

/// Une icône et son texte, pour un bouton ou une mention.
struct IconLabel: View {
    let title: String
    let icon: LineIcon
    var size: CGFloat = 15

    init(_ title: String, icon: LineIcon, size: CGFloat = 15) {
        (self.title, self.icon, self.size) = (title, icon, size)
    }

    var body: some View {
        HStack(spacing: size * 0.45) {
            LineIconView(icon: icon, size: size, weight: 2.3)
            Text(title)
        }
    }
}

/// La coche dans son rond : c'est fait, ou c'est ce choix-là.
struct CheckBadge: View {
    var size: CGFloat = 18

    var body: some View {
        LineIconView(icon: .check, size: size * 0.68, weight: 3.2).foregroundStyle(Theme.lime950)
            .frame(width: size, height: size)
            .background(Circle().fill(Theme.lime400))
    }
}
