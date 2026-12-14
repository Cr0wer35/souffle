import SouffleCore
import SwiftUI

/// Réglages › Correction : ce que fait un mode, joué en boucle. Les trois cartes tapent la même phrase au même moment :
/// seule la suite change. Le pointillé, la suggestion et le fond citron sont ceux de la vraie correction.
/// Avec « Réduire les animations », ou fenêtre fermée ou en arrière-plan, l'instant qui les distingue le mieux, immobile.
struct CorrectionDemo: View {
    let mode: CorrectionMode
    let gesture: CorrectionGesture
    /// Tab corrige aussi ; sinon, la touche de correction seule.
    let acceptsTab: Bool
    /// Le champ miniature : blanc sur la carte choisie, qui est citron.
    let fieldColor: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.rendersStillAnimations) private var rendersStill
    @Environment(\.controlActiveState) private var windowState

    var body: some View {
        if reduceMotion || rendersStill || windowState == .inactive {
            scene(at: CorrectionDemoMoment.telling)
        } else {
            TimelineView(CorrectionDemoSchedule()) { context in
                scene(at: CorrectionDemoMoment.time(in: context.date))
            }
        }
    }

    private func scene(at time: Double) -> some View {
        CorrectionScene(mode: mode, hint: mode == .onDemand || !acceptsTab ? .gesture(gesture) : .tab, moment: .init(at: time),
                        fieldColor: fieldColor)
    }
}

/// Un instant de la boucle.
struct CorrectionDemoMoment: Equatable {
    static let sentence = "On se voie demain"
    static let corrected = "On se voit demain"
    /// Juste avant la touche : la phrase est tapée, et ce que Souffle montre est là.
    static let telling = 3.6

    private static let keystroke = 0.08
    private static let proposal = 2.2
    private static let keyAppears = 3.2
    private static let press = 4.0
    private static let release = 4.25
    private static let flashEnds = 5.2
    private static let end = 6.6
    private static let length = 7.0

    /// Les instants où l'image change : rien n'est redessiné entre deux.
    static let changes = (1...sentence.count).map { Double($0) * keystroke }
        + [proposal, keyAppears, press, release, flashEnds, end, length]

    let typed: Int
    let isProposed: Bool
    let showsKey: Bool
    let isPressed: Bool
    let isCorrected: Bool
    let isFlashing: Bool
    let isFading: Bool

    init(at time: Double) {
        typed = min(Self.sentence.count, Int((time / Self.keystroke).rounded(.down)))
        isProposed = (Self.proposal..<Self.press).contains(time)
        showsKey = (Self.keyAppears..<Self.flashEnds).contains(time)
        isPressed = (Self.press..<Self.release).contains(time)
        isCorrected = time >= Self.press
        isFlashing = (Self.press..<Self.flashEnds).contains(time)
        isFading = time >= Self.end
    }

    /// La même heure pour toutes les cartes.
    static func time(in date: Date) -> Double {
        date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: length)
    }

    /// Juste après le prochain changement : pile dessus, l'arrondi des dates montrerait parfois encore l'image d'avant.
    static func next(after date: Date) -> Date {
        let now = time(in: date)
        let next = changes.first { $0 > now } ?? length
        return date.addingTimeInterval(next - now + 0.001)
    }
}

private struct CorrectionDemoSchedule: TimelineSchedule {
    func entries(from start: Date, mode: TimelineScheduleMode) -> AnyIterator<Date> {
        var date: Date?
        return AnyIterator {
            let next = date.map(CorrectionDemoMoment.next) ?? start
            date = next
            return next
        }
    }
}

/// Un champ de texte en miniature, ce que Souffle y montre, et la touche que l'on presse.
struct CorrectionScene: View {
    let mode: CorrectionMode
    let hint: SuggestionView.AcceptHint
    let moment: CorrectionDemoMoment
    var fieldColor = Theme.surface

    private static let suggestionScale = 0.8

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            field
            ZStack(alignment: .topLeading) {
                if showsSuggestion {
                    suggestion.transition(.opacity.combined(with: .offset(y: 4)))
                } else if moment.showsKey, mode != .suggestion {
                    Keycap(label: keyLabel, pressed: moment.isPressed).transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 54, maxHeight: 54, alignment: .topLeading)
        }
        .opacity(moment.isFading ? 0 : 1)
        .animation(.easeOut(duration: 0.18), value: moment)
        .accessibilityHidden(true)
    }

    /// Seule, sans la carte de suggestion, la touche dit aussi son nom.
    private var keyLabel: String {
        switch hint {
        case .tab: "\(hint.keyLabel)\u{00A0}Tab"
        case .gesture: hint.keyLabel
        }
    }

    private var field: some View {
        HStack(spacing: 0) {
            sentence
            Rectangle().fill(Theme.ink).frame(width: 1.5, height: 16).padding(.leading, 1)
        }
        .font(AppFont.font(14)).foregroundStyle(Theme.ink)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, minHeight: 38, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(fieldColor))
    }

    /// Le mot à corriger est à part : le pointillé et le fond citron se posent sur lui.
    private var sentence: some View {
        let words = (moment.isCorrected ? CorrectionDemoMoment.corrected : CorrectionDemoMoment.sentence)
            .prefix(moment.typed).split(separator: " ", omittingEmptySubsequences: false)
        return HStack(spacing: 0) {
            ForEach(Array(words.enumerated()), id: \.offset) { index, word in
                if index == 2 {
                    Text(word).background { mark(.flash, shown: mode == .onDemand && moment.isFlashing) }
                        .overlay { mark(.underline, shown: mode == .discreet && moment.isProposed) }
                } else {
                    Text(word)
                }
                if index < words.count - 1 { Text(" ") }
            }
        }
        .lineLimit(1).fixedSize()
    }

    private func mark(_ style: UnderlineView.Style, shown: Bool) -> some View {
        GeometryReader { word in
            UnderlineView(rects: [CGRect(origin: .zero, size: word.size)], style: style, size: word.size)
        }
        .opacity(shown ? 1 : 0)
    }

    /// Elle reste le temps de la touche, pour qu'on voie d'où vient la correction.
    private var showsSuggestion: Bool { mode == .suggestion && (moment.isProposed || moment.isPressed) }

    private var suggestion: some View {
        let diff = CorrectionDiff(original: CorrectionDemoMoment.sentence, corrected: CorrectionDemoMoment.corrected)
        return SuggestionView(content: .suggestion(original: CorrectionDemoMoment.sentence, changes: diff.changes, hint: hint),
                              isPressed: moment.isPressed)
            .padding(-SuggestionView.shadowMargin)
            .fixedSize()
            .scaleEffect(Self.suggestionScale, anchor: .topLeading)
    }
}
