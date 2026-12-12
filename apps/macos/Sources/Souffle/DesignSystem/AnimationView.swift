import Lottie
import SwiftUI

/// Animations de Souffle (Resources/Animations/<nom>.json), dessinées par scripts/animations/generate.py.
enum SouffleAnimation: String, CaseIterable {
    case mascotIdle = "mascot-idle"
    case mascotHappy = "mascot-happy"
    case mascotSleepy = "mascot-sleepy"
    case flame
    case confetti
    case goalCheck = "goal-check"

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

/// Joue une animation de Souffle, en boucle ou une fois. `replay` la relance à chaque changement de valeur.
/// Avec « Réduire les animations », la dernière image est montrée, immobile.
struct AnimationView: View {
    let animation: SouffleAnimation
    var loops = true
    var replay: Int = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.rendersStillAnimations) private var rendersStill

    var body: some View {
        if rendersStill {
            // Rendu des écrans en PNG : une image fixe à mi-parcours, à la place de la vue AppKit.
            GeometryReader { proxy in
                if let loaded = animation.animation,
                   let image = LottieStill.image(of: loaded, at: loops ? 0.5 : 1, size: proxy.size, scale: 2) {
                    Image(decorative: image, scale: 2)
                }
            }
        } else {
            player
        }
    }

    private var player: some View {
        LottieView(animation: animation.animation)
            .resizable()
            .playbackMode(playbackMode)
            .id(replay)
            .accessibilityHidden(true)
    }

    private var playbackMode: LottiePlaybackMode {
        if reduceMotion { return .paused(at: .progress(loops ? 0 : 1)) }
        return .playing(.fromProgress(0, toProgress: 1, loopMode: loops ? .loop : .playOnce))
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
