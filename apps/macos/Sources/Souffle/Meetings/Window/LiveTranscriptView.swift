import SouffleCore
import SwiftUI

/// « En direct » : ce qui se dit, au fur et à mesure. Le texte validé en noir, les mots en train d'être dits en gris.
struct LiveTranscriptView: View {
    @Bindable var model: CallWindowModel
    let call: LiveCall
    let isPaused: Bool
    @Environment(\.rendersStillAnimations) private var rendersStill

    /// Un appel d'une heure compte des centaines de prises de parole : les premières se lisent dans l'onglet Réunions.
    private static let longest = 80

    var body: some View {
        let turns = call.turns
        if turns.isEmpty, call.partials.current == nil {
            Text(isPaused ? "En pause\u{00A0}: rien n’est transcrit." : "Dès que quelqu’un parle, le texte arrive ici.")
                .font(AppFont.font(14)).foregroundStyle(Theme.secondaryText)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else if rendersStill {
            list(turns).frame(maxHeight: .infinity, alignment: .top).clipped()
        } else {
            scrolling(turns)
        }
    }

    private func scrolling(_ turns: [SpeakerTurn]) -> some View {
        ScrollView {
            list(turns).background(ScrollFollower(followsEnd: $model.followsEnd))
        }
        .overlay(alignment: .bottom) { if !model.followsEnd { backToEnd } }
        .onAppear { model.followsEnd = true }
    }

    private var backToEnd: some View {
        Button { model.followsEnd = true } label: {
            IconLabel("Revenir au direct", icon: .arrowDown, size: 13)
                .font(AppFont.font(12, .semibold)).foregroundStyle(Theme.lime950)
                .padding(.horizontal, 12).frame(height: 28)
                .background(Capsule().fill(Theme.lime100).shadow(color: .black.opacity(0.12), radius: 6, y: 2))
        }
        .buttonStyle(.plain)
        .padding(.bottom, 4)
    }

    private func list(_ turns: [SpeakerTurn]) -> some View {
        let shown = model.shown(of: turns.count, atMost: Self.longest)
        let partial = call.partials.current
        let continues = partial != nil && partial?.source == turns.last?.source
        return VStack(alignment: .leading, spacing: 10) {
            if shown.lowerBound > 0 {
                Text("Le début se lit dans l’onglet Réunions.").font(AppFont.font(12)).foregroundStyle(Theme.secondaryText)
            }
            ForEach(shown, id: \.self) { index in
                row(turns[index], saying: continues && index == turns.count - 1 ? partial?.text : nil)
            }
            if let partial, !continues {
                VStack(alignment: .leading, spacing: 2) {
                    if partial.source == .microphone { name("Moi", source: .microphone, speakerIndex: nil) }
                    Text(partial.text).font(AppFont.font(14)).lineSpacing(3).foregroundStyle(Theme.secondaryText)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ turn: SpeakerTurn, saying partial: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                name(turn.label, source: turn.source, speakerIndex: turn.speakerIndex)
                Text(MeetingClock.label(turn.startMs)).font(AppFont.font(12)).monospacedDigit().foregroundStyle(Theme.secondaryText)
            }
            (Text(turn.text).foregroundStyle(Theme.ink)
                + Text(partial.map { " " + $0 } ?? "").foregroundStyle(Theme.secondaryText))
                .font(AppFont.font(14)).lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func name(_ label: String, source: TranscriptSource, speakerIndex: Int?) -> some View {
        Text(label).font(AppFont.font(12, .semibold))
            .foregroundStyle(MeetingColors.voice(source: source, speakerIndex: speakerIndex))
    }
}
