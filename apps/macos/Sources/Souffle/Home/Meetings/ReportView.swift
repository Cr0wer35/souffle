import SouffleCore
import SwiftUI

/// Un compte rendu à lire : l'essentiel en tête, ce qui a été décidé et qui fait quoi dans des cartes, puis la réunion par
/// sujets, dans l'ordre voulu par l'utilisateur. Un crayon et du gras disent ce qui vient de ses notes. Chaque ligne datée
/// porte son heure : un clic montre le passage dans la transcription.
struct ReportView: View {
    /// Au-delà, une ligne se perd des yeux.
    static let readingWidth: CGFloat = 720
    /// Un résumé d'avant les sujets racontait toute la réunion : il garde la taille du texte.
    private static let longestLead = 360

    let notes: MeetingNotes
    /// Il s'écrit sous les yeux : la mascotte tient la place de la suite.
    var isWriting = false
    var toggleAction: (Int) -> Void = { _ in }
    var showPassage: (Int) -> Void = { _ in }

    /// Court, c'est une seule liste, sans titres.
    private var isFlat: Bool { notes.recipe.style == .short }

    var body: some View {
        VStack(alignment: .leading, spacing: isFlat ? 10 : 24) {
            ForEach(Array(notes.parts.enumerated()), id: \.offset) { _, part in
                switch part {
                case .summary(let text): summary(text)
                case .decisions(let decisions): card("Décisions", icon: .check) { points(decisions) }
                case .actions(let items): card("Qui fait quoi", icon: .people) { actions(items) }
                case .openQuestions(let questions): card("Resté ouvert", icon: .hourglass) { points(questions) }
                case .section(let section): subject(section)
                }
            }
            .transition(.opacity)
            if isWriting { next }
        }
        .frame(maxWidth: Self.readingWidth, alignment: .leading)
        .animation(.easeOut(duration: 0.2), value: isWriting ? lineCount : 0)
    }

    private var lineCount: Int {
        notes.decisions.count + notes.actions.count + notes.openQuestions.count + notes.sections.reduce(0) { $0 + 1 + $1.points.count }
    }

    private func summary(_ text: String) -> some View {
        let isLead = !isFlat && text.count <= Self.longestLead
        return Text(text).font(AppFont.font(isLead ? 17 : 15)).lineSpacing(isLead ? 6 : 5).foregroundStyle(Theme.ink)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var next: some View {
        HStack(spacing: 8) {
            AnimationView(animation: .mascotWriting, playback: .loop).frame(width: 40, height: 40)
            Text("Souffle écrit la suite…").font(AppFont.font(14)).foregroundStyle(Theme.secondaryText)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Parties

    @ViewBuilder
    private func card(_ title: String, icon: LineIcon, @ViewBuilder lines: () -> some View) -> some View {
        if isFlat {
            lines()
        } else {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    LineIconView(icon: icon, size: 14, weight: 2.4).foregroundStyle(Theme.lime800)
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(Theme.lime100))
                    Text(title).headline(16).foregroundStyle(Theme.ink)
                }
                lines()
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: CardCorner.standard).fill(Color.white))
            .overlay(RoundedRectangle(cornerRadius: CardCorner.standard).strokeBorder(Theme.border))
        }
    }

    private func subject(_ section: NoteSection) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            Text(section.title).headline(18).foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            points(section.points)
        }
        .padding(.top, 4)
    }

    private func points(_ points: [NotePoint]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(points.enumerated()), id: \.offset) { _, point in
                line(text(point.text, fromNote: point.fromNote), at: point.atMs) {
                    if point.fromNote != nil { pencil } else { Circle().fill(Theme.lime400).frame(width: 6, height: 6) }
                }
            }
        }
    }

    /// La case à cocher tient la place de la puce ; une action venue d'une note se reconnaît à son texte en gras.
    private func actions(_ actions: [ActionItem]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(actions.enumerated()), id: \.offset) { index, action in
                line(text(action.text, fromNote: action.fromNote).strikethrough(action.done, color: Theme.muted)
                    .foregroundStyle(action.done ? Theme.secondaryText : Theme.ink), at: action.atMs) {
                    checkbox(action.done) { toggleAction(index) }
                } below: {
                    if action.owner != nil || action.due != nil {
                        HStack(spacing: 14) {
                            if let owner = action.owner { detail(owner, icon: .person) }
                            if let due = action.due { detail(due, icon: .clock) }
                        }
                    }
                }
            }
        }
    }

    private func detail(_ text: String, icon: LineIcon) -> some View {
        HStack(alignment: .top, spacing: 5) {
            LineIconView(icon: icon, size: 13, weight: 2.1).padding(.top, 1)
            Text(text).font(AppFont.font(12.5, .medium)).fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Theme.secondaryText)
    }

    // MARK: - Lignes

    private func line(_ text: Text, at milliseconds: Int?, @ViewBuilder mark: () -> some View,
                      @ViewBuilder below: () -> some View = { EmptyView() }) -> some View {
        HStack(alignment: .top, spacing: 10) {
            mark().frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 5) {
                text.font(AppFont.font(14)).lineSpacing(4).foregroundStyle(Theme.ink).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                below()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 2)
            // L'heure n'est juste qu'une fois la ligne entière.
            if !isWriting { time(milliseconds).padding(.top, 3) }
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
            CheckBox(isOn: done).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isWriting)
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

/// Une case à cocher, la même dans le compte rendu et dans « Mes notes ».
struct CheckBox: View {
    static let side: CGFloat = 16
    static let corner: CGFloat = 4

    let isOn: Bool

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: Self.corner).fill(isOn ? Theme.lime400 : Color.white)
            RoundedRectangle(cornerRadius: Self.corner).stroke(isOn ? Theme.lime600 : Theme.muted, lineWidth: 1.5)
            if isOn {
                LineIconView(icon: .check, size: 12, weight: 3.4).foregroundStyle(Theme.lime950)
            }
        }
        .frame(width: Self.side, height: Self.side)
    }
}
