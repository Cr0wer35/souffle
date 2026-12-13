import Lottie
import SwiftUI

/// Animations de Souffle (Resources/Animations/<nom>.json), dessinées par scripts/animations/generate.py.
enum SouffleAnimation: String, CaseIterable {
    case mascotIdle = "mascot-idle"
    case mascotHappy = "mascot-happy"
    case mascotSleepy = "mascot-sleepy"
    /// Pendant l'enregistrement d'une réunion, en boucle.
    case mascotWriting = "mascot-writing"
    case flame
    case confetti
    case goalCheck = "goal-check"
    // Icônes de la barre latérale (scripts/animations/icons.py).
    case iconHome = "icon-home"
    case iconHistory = "icon-history"
    case iconMeetings = "icon-meetings"
    case iconInsights = "icon-insights"
    case iconDictionary = "icon-dictionary"
    case iconSnippets = "icon-snippets"
    case iconStyle = "icon-style"
    case iconSettings = "icon-settings"
    case iconPrivacy = "icon-privacy"
    case iconCorrection = "icon-correction"
    case iconDictation = "icon-dictation"
    case iconAccount = "icon-account"
    case iconKey = "icon-key"

    /// Chargée une fois par lancement. nil si le fichier manque ou ne se lit pas : la vue reste vide.
    @MainActor var animation: LottieAnimation? {
        if let cached = Self.cache[self] { return cached }
        let loaded = LottieAnimation.named(rawValue, bundle: .main, subdirectory: "Animations")
        if loaded == nil { Log.ui.error("Animation \(self.rawValue, privacy: .public) missing or unreadable") }
        Self.cache[self] = loaded
        return loaded
    }

    @MainActor private static var cache: [SouffleAnimation: LottieAnimation?] = [:]
}

/// Joue une animation de Souffle. Avec « Réduire les animations », l'image d'arrivée est montrée, immobile.
struct AnimationView: View {
    enum Playback: Equatable {
        /// En boucle (mascotte au repos, flamme).
        case loop
        /// Une fois, puis reste sur la dernière image (célébrations).
        case once
        /// Joue jusqu'au bout quand `on` devient vrai, revient au début quand il redevient faux (icône d'onglet).
        case toggle(on: Bool)
        /// Immobile sur sa première image.
        case still
    }

    let animation: SouffleAnimation
    var playback: Playback = .loop
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.rendersStillAnimations) private var rendersStill

    var body: some View {
        if rendersStill {
            // Rendu des écrans en PNG : une image fixe à la place de la vue AppKit.
            GeometryReader { proxy in
                if let loaded = animation.animation,
                   let image = LottieStill.image(of: loaded, at: stillProgress, size: proxy.size, scale: 2) {
                    Image(decorative: image, scale: 2)
                }
            }
        } else {
            LottieView(animation: animation.animation)
                .resizable()
                .playbackMode(playbackMode)
                .accessibilityHidden(true)
        }
    }

    /// Image montrée immobile : milieu d'une boucle, fin d'une animation jouée une fois, état d'un interrupteur.
    private var stillProgress: Double {
        switch playback {
        case .loop: 0.5
        case .once: 1
        case .toggle(let on): on ? 1 : 0
        case .still: 0
        }
    }

    private var playbackMode: LottiePlaybackMode {
        if reduceMotion { return .paused(at: .progress(playback == .loop ? 0 : stillProgress)) }
        switch playback {
        case .loop: return .playing(.fromProgress(0, toProgress: 1, loopMode: .loop))
        case .once: return .playing(.fromProgress(0, toProgress: 1, loopMode: .playOnce))
        case .toggle(let on):
            return on ? .playing(.fromProgress(0, toProgress: 1, loopMode: .playOnce)) : .paused(at: .progress(0))
        case .still:
            return .paused(at: .progress(0))
        }
    }
}

private struct RendersStillAnimationsKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Vrai pour le rendu des écrans en image : les animations sont dessinées immobiles.
    var rendersStillAnimations: Bool {
        get { self[RendersStillAnimationsKey.self] }
        set { self[RendersStillAnimationsKey.self] = newValue }
    }
}
