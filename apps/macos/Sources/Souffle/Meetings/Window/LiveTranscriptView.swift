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
    private static let badgeSpacing: CGFloat = 10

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
        return VStack(alignment: .leading, spacing: 20) {
            if shown.lowerBound > 0 {
                Text("Le début se lit dans l’onglet Réunions.").font(AppFont.font(12)).foregroundStyle(Theme.secondaryText)
            }
            ForEach(shown, id: \.self) { index in
                row(turns[index], saying: continues && index == turns.count - 1 ? partial?.text : nil)
            }
            if let partial, !continues { starting(partial) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, 6)
    }

    /// Une phrase qui commence : on ne sait pas encore quelle voix parle, sauf si c'est la sienne.
    @ViewBuilder
    private func starting(_ partial: LivePartials.Words) -> some View {
        let text = Text(partial.text).font(AppFont.font(14)).lineSpacing(4).foregroundStyle(Theme.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
        if partial.source == .microphone {
            mine(text)
        } else {
            text.padding(.leading, VoiceBadge.side + Self.badgeSpacing)
        }
    }

    /// Comme dans « Questions » : ce que vous dites à droite, en citron ; les autres à gauche, chacun avec sa pastille.
    @ViewBuilder
    private func row(_ turn: SpeakerTurn, saying partial: String?) -> some View {
        if turn.source == .microphone {
            VStack(alignment: .trailing, spacing: 5) {
                time(turn)
                mine(TurnText(turn: turn, saying: partial, color: Theme.lime950))
            }
        } else {
            HStack(alignment: .top, spacing: Self.badgeSpacing) {
                VoiceBadge(turn: turn)
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Text(turn.label).font(AppFont.font(13, .semibold))
                            .foregroundStyle(MeetingColors.voice(source: turn.source, speakerIndex: turn.speakerIndex))
                        time(turn)
                    }
                    TurnText(turn: turn, saying: partial)
                }
                .padding(.top, 5)
            }
            .padding(.trailing, 12)
        }
    }

    private func mine(_ text: some View) -> some View {
        text.padding(.horizontal, 13).padding(.vertical, 9)
            .background(UnevenRoundedRectangle(topLeadingRadius: 16, bottomLeadingRadius: 16, bottomTrailingRadius: 4,
                                               topTrailingRadius: 16).fill(Theme.lime100))
            .padding(.leading, 44)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .accessibilityLabel("Moi")
            .accessibilityElement(children: .contain)
    }

    private func time(_ turn: SpeakerTurn) -> some View {
        Text(MeetingClock.label(turn.startMs)).font(AppFont.font(12)).monospacedDigit().foregroundStyle(Theme.secondaryText)
    }
}
