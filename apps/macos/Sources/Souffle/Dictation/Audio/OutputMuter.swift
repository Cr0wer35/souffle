import Foundation
import SouffleCore

/// Coupe le son du Mac pendant une dictée, puis le rend comme il était.
/// Core Audio peut répondre lentement (casque Bluetooth) : tout passe par une file à part, dans l'ordre des appels.
final class OutputMuter: Sendable {
    /// Ce qui a été coupé, et sur quelle sortie : c'est elle que l'on rend, même si une autre a été choisie entre-temps.
    private struct Held: Codable {
        let deviceUID: String
        let cut: OutputCut
    }

    private static let heldKey = "outputCutWhileDictating"
    private let queue = DispatchQueue(label: "com.cr0wer35.souffle.output-muter", qos: .userInitiated)

    func mute() {
        queue.async { Self.cutCurrentOutput() }
    }

    func restore() {
        queue.async { Self.giveBack() }
    }

    /// À l'arrêt de l'app : le son est rendu avant que le processus ne se termine.
    func restoreBeforeQuitting() {
        queue.sync { Self.giveBack() }
    }

    private static func cutCurrentOutput() {
        guard let output = OutputDevice.current else { return }
        if let held {
            // Dictées rapprochées : la sortie est déjà coupée, son état d'origine est déjà noté.
            guard held.deviceUID != output.uid else { return }
            giveBack()
        }
        let controls = output.controls
        guard let cut = OutputMuteRule.cut(controls) else {
            if controls.isMuted == nil, controls.volume == nil {
                Log.audio.notice("Output has no mute and no volume: sound left on while dictating")
            }
            return
        }
        // Noté avant de couper : si Souffle s'arrête net, le prochain lancement rend le son.
        held = Held(deviceUID: output.uid, cut: cut)
        let isCut = switch cut {
        case .mute: output.setMuted(true)
        case .volume: output.setVolume(0)
        }
        if !isCut {
            held = nil
            Log.audio.notice("Output refused to be muted")
        }
    }

    private static func giveBack() {
        // Sortie débranchée pendant la dictée : elle reste notée, et sera rendue à la prochaine occasion.
        guard let held, let output = OutputDevice.connected(uid: held.deviceUID) else { return }
        defer { self.held = nil }
        guard OutputMuteRule.shouldGiveBack(held.cut, now: output.controls) else { return }
        let isBack = switch held.cut {
        case .mute: output.setMuted(false)
        case .volume(let level): output.setVolume(level)
        }
        if !isBack { Log.audio.error("Output could not be turned back on") }
    }

    /// Gardé dans les réglages, pas en mémoire : il survit à un arrêt brutal.
    private static var held: Held? {
        get { UserDefaults.standard.data(forKey: heldKey).flatMap { try? JSONDecoder().decode(Held.self, from: $0) } }
        set {
            if let newValue, let data = try? JSONEncoder().encode(newValue) {
                UserDefaults.standard.set(data, forKey: heldKey)
            } else {
                UserDefaults.standard.removeObject(forKey: heldKey)
            }
        }
    }
}
