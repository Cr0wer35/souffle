import SouffleCore
import SwiftUI

/// La languette d'enregistrement, collée au bord droit (tasks/notetaker/design.md, écran 1, états 2 à 4) :
/// mascotte qui écrit, point rouge et durée ; au survol « Pause » et « Arrêter » ; en pause, languette claire à
/// bordure ambre, mascotte endormie (« mascot-sleepy »), « En pause · 12:04 », « Reprendre ».
struct RecordingTabView: View {
    @Bindable var model: RecordingTabModel
    /// Glissement vertical le long du bord, en coordonnées d'écran (géré par le panneau).
    var onDrag: (DragPhase) -> Void = { _ in }

    enum DragPhase {
        case changed
        case ended
    }

    static let width: CGFloat = 136
    private static let red = Color(hex: 0xFF3B30)

    var body: some View {
        switch model.phase {
        case .offer(let platform):
            CallOfferCard(platform: platform, consentCopied: model.consentCopied, onRecord: model.onRecordOffer,
                          onDecline: model.onDeclineOffer, onCopyConsent: model.onCopyConsent)
        case .notesReady(let detail):
            NotesReadyCard(detail: detail, onOpen: model.onOpenNotes)
        case .recording, .reconnecting, .paused, .saving, .saved, .notSaved, .stopped:
            tab
        }
    }

    private var tab: some View {
        VStack(spacing: 8) {
            mascot.frame(width: 48, height: 48)
            status
            if showsControls { controls }
        }
        .foregroundStyle(isPaused ? Theme.ink : Color(white: 0.96))
        .padding(.vertical, 12)
        .padding(.horizontal, 10)
        .frame(width: Self.width)
        .background(background)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 2)
            .onChanged { _ in onDrag(.changed) }
            .onEnded { _ in onDrag(.ended) })
        .animation(.spring(duration: 0.3, bounce: 0.2), value: model.isHovered)
        .animation(.spring(duration: 0.3, bounce: 0.2), value: model.phase)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(accessibilityTitle)
    }

    // MARK: - Contenu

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
                Text(clock).font(AppFont.font(14, .semibold)).monospacedDigit()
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

    @ViewBuilder private var controls: some View {
        VStack(spacing: 6) {
            if isPaused {
                TabButton(title: "Reprendre", systemImage: "play.fill", style: .prominent, action: model.onResume)
                if model.isHovered {
                    TabButton(title: "Arrêter", systemImage: "stop.fill", style: .onLight, action: model.onStop)
                }
            } else {
                TabButton(title: "Pause", systemImage: "pause.fill", style: .onDark, action: model.onPause)
                TabButton(title: "Arrêter", systemImage: "stop.fill", style: .onDark, action: model.onStop)
            }
        }
        .transition(.opacity.combined(with: .move(edge: .top)))
    }

    /// Arrondie côté écran seulement : la languette sort du bord droit.
    private var background: some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 18, bottomLeadingRadius: 18)
        return shape
            .fill(isPaused ? Theme.surface : Theme.ink)
            .overlay(shape.strokeBorder(isPaused ? MeetingColors.amber : Color.clear, lineWidth: 2))
            .shadow(color: .black.opacity(0.22), radius: 10, x: -2, y: 4)
    }

    // MARK: - États

    private var isPaused: Bool { model.phase == .paused }

    /// Pause et Arrêter au survol ; en pause, Reprendre reste visible et Arrêter vient au survol.
    private var showsControls: Bool {
        switch model.phase {
        case .recording, .reconnecting: model.isHovered
        case .paused: true
        case .offer, .notesReady, .saving, .saved, .notSaved, .stopped: false
        }
    }

    private var clock: String {
        MeetingClock.label(Int(model.recordedSeconds * 1000))
    }

    private var accessibilityTitle: String {
        isPaused ? "Enregistrement en pause, \(clock)" : "Enregistrement en cours, \(clock)"
    }
}

/// La mascotte du bord droit. Tant que son animation n'est pas livrée, la mascotte au repos, immobile.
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

/// Bouton du bord droit, en capsule, sur fond sombre ou clair.
struct TabButton: View {
    enum Style {
        /// Citron : l'action attendue (Reprendre).
        case prominent
        case onDark
        case onLight
    }

    let title: String
    let systemImage: String
    let style: Style
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .labelStyle(.titleAndIcon)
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
