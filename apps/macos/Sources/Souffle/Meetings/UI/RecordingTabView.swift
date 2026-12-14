import SouffleCore
import SwiftUI

/// La languette d'enregistrement, collée au bord de l'écran (tasks/meeting-window/plan.md, planche « Languette ») :
/// une pastille avec le point rouge et le temps ; ouverte, la mascotte qui écrit et les boutons. En pause, claire à
/// bordure ambre. Les cartes d'un appel prennent la même place.
struct RecordingTabView: View {
    @Bindable var model: RecordingTabModel
    /// Glissement, suivi en coordonnées d'écran par le panneau.
    var onDrag: (DragPhase) -> Void = { _ in }

    enum DragPhase {
        case changed
        case ended
    }

    static let width: CGFloat = 136
    private static let red = Color(hex: 0xFF3B30)
    private static let light = Color(white: 0.96)

    var body: some View {
        content
            .padding(.vertical, EdgeCard.shadowMargin)
            .padding(model.edge.innerSide, EdgeCard.shadowMargin)
            .animation(.spring(duration: 0.25, bounce: 0.1), value: model.form)
            .animation(.spring(duration: 0.25, bounce: 0.1), value: model.phase)
            // Collée au bord même pendant que la fenêtre change de taille.
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: model.edge.alignment)
    }

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .offer(let platform):
            CallOfferCard(platform: platform, consentCopied: model.consentCopied, edge: model.edge,
                          onRecord: model.onRecordOffer, onDecline: model.onDeclineOffer, onCopyConsent: model.onCopyConsent)
        case .notesReady(let detail):
            NotesReadyCard(detail: detail, edge: model.edge, onOpen: model.onOpenNotes)
        case .recording, .reconnecting, .paused, .saving, .saved, .notSaved, .stopped:
            tab
        }
    }

    @ViewBuilder private var tab: some View {
        switch model.form {
        case .none:
            EmptyView()
        case .pill:
            pill.modifier(TabBehaviour(title: accessibilityTitle, onOpen: model.onOpenWindow, onDrag: onDrag))
        case .open(let controls):
            opened(controls: controls)
                .modifier(TabBehaviour(title: accessibilityTitle, onOpen: opensWindow ? model.onOpenWindow : nil, onDrag: onDrag))
        }
    }

    // MARK: - Pastille

    private var pill: some View {
        HStack(spacing: 6) {
            if isPaused {
                Image(systemName: "pause.fill").font(.system(size: 9, weight: .bold))
            } else {
                Circle().fill(model.phase == .reconnecting ? MeetingColors.amber : Self.red).frame(width: 8, height: 8)
            }
            Text(clock).font(AppFont.font(13, .semibold)).monospacedDigit().lineLimit(1)
        }
        .foregroundStyle(isPaused ? MeetingColors.amberText : Self.light)
        .padding(.horizontal, 9)
        .frame(minWidth: 68)
        .frame(height: 28)
        .fixedSize()
        .background(background(radius: 14))
    }

    // MARK: - Ouverte

    private func opened(controls: Bool) -> some View {
        VStack(spacing: 8) {
            mascot.frame(width: 48, height: 48)
            status
            if controls { buttons }
        }
        .foregroundStyle(isPaused ? Theme.ink : Self.light)
        .padding(.vertical, 12)
        .padding(.horizontal, 10)
        .frame(width: Self.width)
        .background(background(radius: 18))
    }

    @ViewBuilder private var mascot: some View {
        if isPaused {
            MascotAnimation(animation: .mascotSleepy, grayed: true)
        } else {
            MascotAnimation(animation: .mascotWriting, grayed: false)
        }
    }

    @ViewBuilder private var status: some View {
        switch model.phase {
        case .recording:
            HStack(spacing: 6) {
                Circle().fill(Self.red).frame(width: 8, height: 8)
                Text(clock).font(AppFont.font(14, .semibold)).monospacedDigit()
            }
        case .reconnecting:
            VStack(spacing: 2) {
                HStack(spacing: 6) {
                    Circle().fill(MeetingColors.amber).frame(width: 8, height: 8)
                    Text(clock).font(AppFont.font(14, .semibold)).monospacedDigit()
                }
                Text("Transcription interrompue, reprise…").multilineTextAlignment(.center).font(AppFont.font(11))
                    .foregroundStyle(MeetingColors.amber)
            }
        case .paused:
            Text("En pause · \(clock)").font(AppFont.font(12, .semibold)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.8)
                .foregroundStyle(MeetingColors.amberText)
        case .saving:
            Text("Fin de la réunion…").multilineTextAlignment(.center).font(AppFont.font(12, .semibold))
        case .saved:
            Text("Réunion enregistrée").multilineTextAlignment(.center).font(AppFont.font(12, .semibold))
        case .notSaved:
            Text("La réunion n’a pas pu être enregistrée").multilineTextAlignment(.center).font(AppFont.font(11, .medium))
                .foregroundStyle(MeetingColors.amber)
        case .stopped(let reason):
            Text("Enregistrement arrêté\u{00A0}: \(reason)").multilineTextAlignment(.center).font(AppFont.font(11, .medium))
                .foregroundStyle(MeetingColors.amber)
        case .offer, .notesReady:
            EmptyView() // une carte, montrée à la place de la languette
        }
    }

    @ViewBuilder private var buttons: some View {
        VStack(spacing: 8) {
            if isPaused {
                TabButton(title: "Reprendre", systemImage: "play.fill", style: .prominent, action: model.onResume)
                TabButton(title: "Mes notes", style: .onLight, action: model.onOpenWindow)
                TabButton(title: "Arrêter", systemImage: "stop.fill", style: .onLight, action: model.onStop)
            } else {
                TabButton(title: "Mes notes", style: .prominent, action: model.onOpenWindow)
                TabButton(title: "Pause", systemImage: "pause.fill", style: .onDark, action: model.onPause)
                TabButton(title: "Arrêter", systemImage: "stop.fill", style: .onDark, action: model.onStop)
            }
        }
    }

    private func background(radius: CGFloat) -> some View {
        let shape = model.edge.shape(radius: radius)
        return shape
            .fill(isPaused ? Color.white : Theme.ink)
            .overlay(shape.strokeBorder(isPaused ? MeetingColors.amber : Color.clear, lineWidth: 2))
            .edgeShadow(model.edge)
    }

    // MARK: - États

    private var isPaused: Bool { model.phase == .paused }

    /// Une réunion qui se ferme n'a plus de petite fenêtre.
    private var opensWindow: Bool {
        switch model.phase.moment {
        case .recording, .reconnecting, .paused: true
        case .ending, .trouble: false
        }
    }

    private var clock: String {
        MeetingClock.label(Int(model.recordedSeconds * 1000))
    }

    private var accessibilityTitle: String {
        isPaused ? "Enregistrement en pause, \(clock)" : "Enregistrement en cours, \(clock)"
    }
}

/// Un clic ouvre la petite fenêtre ; au-delà de 4 points, c'est un glissement.
private struct TabBehaviour: ViewModifier {
    let title: String
    let onOpen: (() -> Void)?
    let onDrag: (RecordingTabView.DragPhase) -> Void

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .onTapGesture { onOpen?() }
            .gesture(DragGesture(minimumDistance: 4)
                .onChanged { _ in onDrag(.changed) }
                .onEnded { _ in onDrag(.ended) })
            .accessibilityElement(children: .contain)
            .accessibilityLabel(title)
    }
}

/// La mascotte du bord de l'écran. Tant que son animation n'est pas livrée, la mascotte au repos, immobile.
struct MascotAnimation: View {
    let animation: SouffleAnimation
    let grayed: Bool

    var body: some View {
        Group {
            if animation.animation != nil {
                AnimationView(animation: animation, playback: .loop)
            } else {
                AnimationView(animation: .mascotIdle, playback: .still)
            }
        }
        .grayscale(grayed ? 1 : 0)
        .opacity(grayed ? 0.7 : 1)
    }
}

/// Bouton du bord de l'écran, en capsule, sur fond sombre ou clair.
struct TabButton: View {
    enum Style {
        /// Citron : l'action attendue (Reprendre).
        case prominent
        case onDark
        case onLight
    }

    let title: String
    var systemImage: String?
    let style: Style
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let systemImage { Image(systemName: systemImage) }
                Text(title)
            }
                .font(AppFont.font(12, .semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .foregroundStyle(foreground)
                .background(Capsule().fill(fill))
        }
        .buttonStyle(.plain)
    }

    private var foreground: Color {
        switch style {
        case .prominent: Theme.lime950
        case .onDark: Color(white: 0.96)
        case .onLight: Theme.ink
        }
    }

    private var fill: Color {
        switch style {
        case .prominent: Theme.lime400
        case .onDark: Color(white: 1, opacity: 0.12)
        case .onLight: Theme.border
        }
    }
}
