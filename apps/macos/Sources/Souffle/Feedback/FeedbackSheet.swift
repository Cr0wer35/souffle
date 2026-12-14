import SouffleCore
import SwiftUI

/// « Dites-nous tout. », par-dessus la fenêtre principale.
struct FeedbackSheet: View {
    @Bindable var model: FeedbackModel

    var body: some View {
        ZStack {
            Theme.ink.opacity(0.34).contentShape(Rectangle()).onTapGesture(perform: model.close).accessibilityHidden(true)
            Group {
                if model.phase == .sent { thanks } else { form }
            }
            .padding(.horizontal, 32).padding(.top, 30).padding(.bottom, 28)
            .frame(width: 480)
            // L'ombre sur le fond seul : posée sur l'ensemble, chaque bouton aurait la sienne.
            .background(RoundedRectangle(cornerRadius: 26).fill(Color.white).shadow(color: .black.opacity(0.28), radius: 40, y: 30))
        }
        .animation(Motion.reveal, value: model.phase)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Votre avis")
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Dites-nous tout.").headline(27)
                Spacer()
                Button(action: model.close) { LineIconView(icon: .close, size: 18).frame(width: 28, height: 28).contentShape(Rectangle()) }
                    .buttonStyle(.plain).foregroundStyle(Theme.secondaryText)
                    .keyboardShortcut(.cancelAction).accessibilityLabel("Fermer")
            }
            HStack(spacing: 8) {
                ForEach(Feedback.Kind.allCases, id: \.self) { kind in
                    KindTile(kind: kind, selected: model.kind == kind) { model.kind = kind }
                }
            }
            NotesEditor(text: $model.message, placeholder: model.kind.placeholder, takesFocus: true, onEscape: model.close)
                .padding(.horizontal, 16).padding(.vertical, 14)
                .frame(height: 132)
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.border))
            if let problem {
                Text(problem).font(AppFont.font(13)).foregroundStyle(StatusColors.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 20) {
                Text(whatLeaves).font(AppFont.font(12)).lineSpacing(3).foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button(buttonTitle, action: model.send)
                    .buttonStyle(PrimaryButtonStyle(height: 40)).fixedSize()
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(!model.canSend)
            }
            .padding(.top, 6)
        }
    }

    private var problem: String? {
        model.isTooLong ? "C’est un peu long\u{00A0}: 2\u{202F}000\u{00A0}caractères au plus." : model.failure
    }

    private var whatLeaves: String {
        model.goesByMail
            ? "Écrivez, ou maintenez fn et dites-le.\nUn e-mail s’ouvre, déjà rempli\u{00A0}: à vous de l’envoyer."
            : "Écrivez, ou maintenez fn et dites-le.\nPartent aussi\u{00A0}: votre adresse, les versions de Souffle et de macOS."
    }

    private var buttonTitle: String {
        if model.phase == .sending { return "Envoi…" }
        if model.goesByMail { return "Ouvrir l’e-mail" }
        return model.failure == nil ? "Envoyer" : "Réessayer"
    }

    private var thanks: some View {
        VStack(spacing: 8) {
            AnimationView(animation: .mascotHappy).frame(width: 130, height: 130)
            Text("Merci, c’est noté.").headline(27).padding(.top, 8)
            Text("Si on a une question, on vous écrit.").font(AppFont.font(15)).foregroundStyle(Theme.secondaryText)
            Button("Fermer", action: model.close).buttonStyle(SecondaryButtonStyle())
                .keyboardShortcut(.cancelAction).padding(.top, 16)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct KindTile: View {
    let kind: Feedback.Kind
    let selected: Bool
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            VStack(alignment: .leading, spacing: 8) {
                LineIconView(icon: kind.icon, size: 20)
                Text(kind.title).font(AppFont.font(13, .semibold)).lineLimit(1).fixedSize()
            }
            .foregroundStyle(selected ? Theme.lime950 : Theme.ink)
            .padding(.horizontal, 12).padding(.vertical, 13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14).fill(selected ? Theme.lime200 : Theme.surface))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .animation(.easeOut(duration: 0.15), value: selected)
    }
}

private extension Feedback.Kind {
    var title: String {
        switch self {
        case .bug: "Ça ne marche pas"
        case .idea: "J’ai une idée"
        case .love: "J’aime bien"
        }
    }

    var icon: LineIcon {
        switch self {
        case .bug: .exclamation
        case .idea: .pen
        case .love: .check
        }
    }

    var placeholder: String {
        switch self {
        case .bug: "Que s’est-il passé, et dans quelle app\u{00A0}?"
        case .idea: "Qu’est-ce qui vous simplifierait la vie\u{00A0}?"
        case .love: "Qu’est-ce qui vous plaît\u{00A0}?"
        }
    }
}
