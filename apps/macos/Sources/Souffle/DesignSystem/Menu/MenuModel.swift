import Observation
import SwiftUI

/// Une chose à choisir dans un menu de Souffle.
struct MenuChoice: Identifiable {
    let title: String
    var icon: LineIcon?
    /// À la place de l'icône, en grand : un choix qui se dessine (`MenuLine.tiles`).
    var picture: AnyView?
    var isSelected = false
    var isEnabled = true
    var isDestructive = false
    /// Mène à une autre page.
    var opens = false
    let run: () -> Void

    var id: String { title }
}

enum MenuLine {
    case row(MenuChoice)
    /// Des choix dessinés, côte à côte, sous un titre.
    case tiles(title: String, [MenuChoice])

    var choices: [MenuChoice] {
        switch self {
        case .row(let choice): [choice]
        case .tiles(_, let choices): choices
        }
    }
}

/// Ce qu'un menu ouvert montre, et le choix que le clavier ou la souris désigne.
@MainActor
@Observable
final class MenuModel {
    struct Position: Equatable {
        var line: Int
        var column: Int
    }

    /// Les groupes, séparés par un filet.
    let groups: [[MenuLine]]
    private(set) var pointed: Position?
    @ObservationIgnored private let close: () -> Void

    private var lines: [MenuLine] { groups.flatMap { $0 } }

    init(groups: [[MenuLine]], close: @escaping () -> Void) {
        self.groups = groups.filter { !$0.isEmpty }
        self.close = close
        // Un choix parmi d'autres s'ouvre sur celui d'aujourd'hui, comme un menu de macOS.
        if let line = lines.firstIndex(where: { $0.choices.contains(where: \.isSelected) }),
           let column = lines[line].choices.firstIndex(where: \.isSelected) {
            pointed = Position(line: line, column: column)
        }
    }

    /// Numéro de la première ligne d'un groupe, parmi toutes.
    func firstLine(ofGroup group: Int) -> Int {
        groups.prefix(group).reduce(0) { $0 + $1.count }
    }

    func point(_ position: Position?) {
        if let position, !choice(at: position).isEnabled { return }
        pointed = position
    }

    /// ↑ ↓ : la ligne d'à côté où quelque chose peut être choisi.
    func moveLine(by step: Int) {
        var line = pointed?.line ?? (step > 0 ? -1 : lines.count)
        while true {
            line += step
            guard lines.indices.contains(line) else { return }
            let choices = lines[line].choices
            if let column = choices.firstIndex(where: { $0.isEnabled && $0.isSelected }) ?? choices.firstIndex(where: \.isEnabled) {
                pointed = Position(line: line, column: column)
                return
            }
        }
    }

    /// ← → : le choix dessiné d'à côté.
    func moveColumn(by step: Int) {
        guard let pointed else { return moveLine(by: 1) }
        let next = Position(line: pointed.line, column: pointed.column + step)
        guard lines[next.line].choices.indices.contains(next.column), choice(at: next).isEnabled else { return }
        self.pointed = next
    }

    var pointedChoice: MenuChoice? { pointed.map(choice) }

    func runPointed() {
        if let pointedChoice { run(pointedChoice) }
    }

    /// Le menu se ferme d'abord : ce que le choix ouvre (un champ, une autre page) reçoit le clavier.
    func run(_ choice: MenuChoice) {
        guard choice.isEnabled else { return }
        close()
        choice.run()
    }

    private func choice(at position: Position) -> MenuChoice {
        lines[position.line].choices[position.column]
    }
}
