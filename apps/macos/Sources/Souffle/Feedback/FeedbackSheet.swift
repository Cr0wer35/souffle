import SouffleCore
import SwiftUI

/// « Dites-nous tout. », ou « Cette dictée est fausse ? », par-dessus la fenêtre principale.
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
                Text(model.dictation == nil ? "Dites-nous tout." : "Cette dictée est fausse\u{00A0}?").headline(27)
                Spacer()
                Button(action: model.close) { LineIconView(icon: .close, size: 18).frame(width: 28, height: 28).contentShape(Rectangle()) }
                    .buttonStyle(.plain).foregroundStyle(Theme.secondaryText)
                    .keyboardShortcut(.cancelAction).accessibilityLabel("Fermer")
            }
            if let dictation = model.dictation {
                HeardAndWritten(record: dictation)
                editor($model.expected, placeholder: Feedback.Kind.dictation.placeholder, height: 92)
            } else {
                HStack(spacing: 8) {
                    ForEach(Feedback.Kind.offered, id: \.self) { kind in
                        KindTile(kind: kind, selected: model.kind == kind) { model.kind = kind }
                    }
                }
                editor($model.message, placeholder: model.kind.placeholder, height: 132)
            }
            if model.asksForAddress {
                TextField(text: $model.replyTo, prompt: Text.fieldExample("Votre e-mail, pour vous répondre (facultatif)")) {
                    Text("Votre e-mail")
                }
                .textFieldStyle(.plain).font(AppFont.font(14))
                .textContentType(.emailAddress)
                .padding(.horizontal, 16).frame(height: 44)
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.border))
            }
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

    private func editor(_ text: Binding<String>, placeholder: String, height: CGFloat) -> some View {
        NotesEditor(text: text, placeholder: placeholder, takesFocus: true, onEscape: model.close)
            .padding(.horizontal, 16).padding(.vertical, 14)
            .frame(height: height)
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.border))
    }

    private var problem: String? {
        if model.isTooLong { return "C’est un peu long\u{00A0}: 2\u{202F}000\u{00A0}caractères au plus." }
        if !model.replyToLooksRight { return "Cette adresse semble incomplète." }
        return model.failure
    }

    private var whatLeaves: String {
        let who = model.asksForAddress ? "votre adresse si vous la donnez" : "votre adresse"
        if model.dictation != nil {
            return "Partent ces textes, vos versions et \(who).\nLes textes sont effacés dès que c’est réglé."
        }
        return "Écrivez, ou maintenez fn et dites-le.\nPartent aussi\u{00A0}: les versions de Souffle et de macOS, et \(who)."
    }

    private var buttonTitle: String {
        if model.phase == .sending { return "Envoi…" }
        return model.failure == nil ? "Envoyer" : "Réessayer"
    }

    private var thanks: some View {
        VStack(spacing: 8) {
            AnimationView(animation: .mascotHappy).frame(width: 130, height: 130)
            Text("Bien reçu, merci.").headline(27).padding(.top, 8)
            Text(model.canBeAnswered ? "Nous revenons vers vous au plus vite." : "Il nous aide à améliorer Souffle.")
                .font(AppFont.font(15)).foregroundStyle(Theme.secondaryText)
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
        case .dictation: "Dictée fausse"
        }
    }

    var icon: LineIcon {
        switch self {
        case .bug: .exclamation
        case .idea: .pen
        case .love: .check
        case .dictation: .exclamation
        }
    }

    var placeholder: String {
        switch self {
        case .bug: "Que s’est-il passé, et dans quelle app\u{00A0}?"
        case .idea: "Qu’est-ce qui vous simplifierait la vie\u{00A0}?"
        case .love: "Qu’est-ce qui vous plaît\u{00A0}?"
        case .dictation: "Qu’est-ce qui aurait dû être écrit\u{00A0}?"
        }
    }
}
