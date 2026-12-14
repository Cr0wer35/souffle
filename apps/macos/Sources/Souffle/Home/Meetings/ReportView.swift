import SouffleCore
import SwiftUI

/// Un compte rendu à lire : ses parties, dans l'ordre voulu par l'utilisateur. Un crayon et du gras disent ce qui vient de
/// ses notes. Chaque ligne datée porte son heure : un clic montre le passage dans la transcription.
struct ReportView: View {
    let notes: MeetingNotes
    var toggleAction: (Int) -> Void = { _ in }
    var showPassage: (Int) -> Void = { _ in }

    /// Court, c'est une seule liste, sans titres.
    private var isFlat: Bool { notes.recipe.style == .short }

    var body: some View {
        VStack(alignment: .leading, spacing: isFlat ? 8 : 22) {
            ForEach(Array(notes.parts.enumerated()), id: \.offset) { _, part in
                switch part {
                case .summary(let text): summary(text)
                case .decisions(let decisions): points("Décisions", decisions)
                case .actions(let items): actions(items)
                case .openQuestions(let questions): points("Resté ouvert", questions)
                case .section(let section): points(section.title, section.points)
                }
            }
        }
    }

    private func summary(_ text: String) -> some View {
        Text(text).font(AppFont.font(15)).lineSpacing(5).foregroundStyle(Theme.ink)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func points(_ title: String, _ points: [NotePoint]) -> some View {
        section(title) {
            ForEach(Array(points.enumerated()), id: \.offset) { _, point in
                line(text(point.text, fromNote: point.fromNote), at: point.atMs) {
                    if point.fromNote != nil { pencil } else { Circle().fill(Theme.muted).frame(width: 5, height: 5) }
                }
            }
        }
    }

    /// La case à cocher tient la place de la puce ; une action venue d'une note se reconnaît à son texte en gras.
    private func actions(_ actions: [ActionItem]) -> some View {
        section("Qui fait quoi") {
            ForEach(Array(actions.enumerated()), id: \.offset) { index, action in
                let who = [action.owner, action.due].compactMap { $0 }.joined(separator: ", ")
                let what = text(action.text, fromNote: action.fromNote).strikethrough(action.done, color: Theme.muted)
                    .foregroundStyle(action.done ? Theme.secondaryText : Theme.ink)
                line(who.isEmpty ? what : what + Text("  \(who)").foregroundStyle(Theme.secondaryText), at: action.atMs) {
                    checkbox(action.done) { toggleAction(index) }
                }
            }
        }
    }

    private func section(_ title: String, @ViewBuilder lines: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if !isFlat { Text(title).headline(17).foregroundStyle(Theme.ink) }
            lines()
        }
    }

    private func line(_ text: Text, at milliseconds: Int?, @ViewBuilder mark: () -> some View) -> some View {
        HStack(alignment: .top, spacing: 10) {
            mark().frame(width: 22, height: 22)
            text.font(AppFont.font(14)).lineSpacing(3).foregroundStyle(Theme.ink).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)
            time(milliseconds).padding(.top, 3)
        }
    }

    /// Le morceau qui vient d'une note de l'utilisateur est en gras.
    private func text(_ text: String, fromNote: String?) -> Text {
        guard let fromNote, let range = text.range(of: fromNote) else { return Text(text) }
        return Text(text[..<range.lowerBound]) + Text(text[range]).font(AppFont.font(14, .semibold)) + Text(text[range.upperBound...])
    }

    private var pencil: some View {
        LineIconView(icon: .pen, size: 13, weight: 2.2).foregroundStyle(Theme.lime700)
            .frame(width: 22, height: 22)
            .background(Circle().fill(Theme.lime100))
            .help("Vient de vos notes")
            .accessibilityLabel("Vient de vos notes")
    }

    private func checkbox(_ done: Bool, toggle: @escaping () -> Void) -> some View {
        Button(action: toggle) {
            ZStack {
                RoundedRectangle(cornerRadius: 4).fill(done ? Theme.lime400 : Color.white)
                RoundedRectangle(cornerRadius: 4).stroke(done ? Theme.lime600 : Theme.muted, lineWidth: 1.5)
                if done {
                    LineIconView(icon: .check, size: 12, weight: 3.4).foregroundStyle(Theme.lime950)
                }
            }
            .frame(width: 16, height: 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(done ? "Marquer comme à faire" : "Marquer comme fait")
    }

    /// L'heure d'une ligne : un clic montre le passage dans la transcription.
    @ViewBuilder
    private func time(_ milliseconds: Int?) -> some View {
        if let milliseconds {
            Button { showPassage(milliseconds) } label: {
                Text(MeetingClock.label(milliseconds)).font(AppFont.font(12)).monospacedDigit()
                    .foregroundStyle(Theme.secondaryText)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .fixedSize()
            .help("Voir le passage")
        }
    }
}
