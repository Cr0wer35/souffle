/// Ce que l'app doit faire après une lecture des signaux d'appel.
public enum CallOfferAction: Equatable, Sendable {
    /// Montrer la carte « Prendre des notes ? ».
    case offer(CallDetection)
    /// Retirer la carte : ignorée trop longtemps, ou l'appel s'est arrêté avant une réponse.
    case withdraw
    /// L'appel enregistré est fini : l'enregistrement s'arrête.
    case callEnded
}

/// Quand proposer de prendre des notes, et quand un appel est fini. Pur : le temps est donné en secondes monotones
/// (`ProcessInfo.systemUptime`), jamais lu ici.
///
/// Un appel, c'est une détection (service et app) suivie tant que son app garde le micro. Il est « fini » quand l'app
/// le lâche plus de `endAfter` secondes : un micro coupé un instant, ou un onglet changé (le titre ne désigne plus le
/// service), ne finit pas l'appel. Une carte déclinée ou ignorée ne revient pas pendant cet appel.
public struct CallOfferPolicy: Sendable {
    /// Le temps de voir que l'appel tient : pas de carte pour un micro ouvert deux secondes.
    public static let offerAfter: Double = 3
    /// La carte se retire seule (tasks/notetaker/design.md).
    public static let offerVisibleFor: Double = 10
    public static let endAfter: Double = 30

    private enum State: Equatable, Sendable {
        case watching
        case seen(CallDetection, since: Double)
        case offered(CallDetection, at: Double)
        /// Déclinée, ignorée, ou enregistrée puis arrêtée : plus de carte tant que l'appel dure.
        case settled(CallDetection)
        case recording(CallDetection)
    }

    private var state: State = .watching
    /// Depuis quand l'app de l'appel suivi n'utilise plus le micro.
    private var offMicrophoneSince: Double?

    public init() {}

    /// L'appel suivi : celui dont l'app est surveillée au micro.
    public var call: CallDetection? {
        switch state {
        case .watching: nil
        case .seen(let call, _), .offered(let call, _), .settled(let call), .recording(let call): call
        }
    }

    public var isRecording: Bool {
        if case .recording = state { true } else { false }
    }

    /// `detection` : ce que voit `CallDetector` (nil pendant un enregistrement, où rien n'est lu par l'accessibilité) ;
    /// `detectedAppUsesMicrophone` : l'app de l'appel suivi (`call`) utilise le micro.
    public mutating func update(detection: CallDetection?, detectedAppUsesMicrophone: Bool, at seconds: Double) -> CallOfferAction? {
        let callOver = followMicrophone(detectedAppUsesMicrophone, at: seconds)
        switch state {
        case .watching:
            if let detection { state = .seen(detection, since: seconds) }
            return nil
        case .seen(let call, let since):
            guard let detection else {
                state = .watching
                return nil
            }
            guard detection == call else {
                state = .seen(detection, since: seconds)
                return nil
            }
            guard seconds - since >= Self.offerAfter else { return nil }
            state = .offered(call, at: seconds)
            return .offer(call)
        case .offered(let call, let at):
            if !detectedAppUsesMicrophone {
                reset()
                return .withdraw
            }
            guard seconds - at >= Self.offerVisibleFor else { return nil }
            state = .settled(call)
            return .withdraw
        case .settled(let call):
            if callOver {
                reset()
            } else if let detection, detection != call {
                // Un autre appel, dans une autre app ou sur un autre service.
                state = .seen(detection, since: seconds)
                offMicrophoneSince = nil
            }
            return nil
        case .recording(let call):
            guard callOver else { return nil }
            state = .settled(call)
            return .callEnded
        }
    }

    /// « Pas cette fois » : plus de carte pour cet appel.
    public mutating func decline() {
        if case .offered(let call, _) = state { state = .settled(call) }
    }

    /// Un enregistrement a commencé (depuis la carte ou le menu) : un appel déjà vu finira l'enregistrement en
    /// finissant.
    public mutating func recordingStarted() {
        switch state {
        case .seen(let call, _), .offered(let call, _), .settled(let call): state = .recording(call)
        case .watching, .recording: break
        }
    }

    /// L'enregistrement s'est arrêté : l'appel, s'il dure, n'est pas reproposé.
    public mutating func recordingStopped() {
        if case .recording(let call) = state { state = .settled(call) }
    }

    /// Plus rien n'est lu (accessibilité retirée, Notetaker éteint) : tout est oublié.
    public mutating func reset() {
        state = .watching
        offMicrophoneSince = nil
    }

    /// Vrai quand l'app de l'appel a lâché le micro depuis `endAfter` secondes.
    private mutating func followMicrophone(_ usesMicrophone: Bool, at seconds: Double) -> Bool {
        guard call != nil, !usesMicrophone else {
            offMicrophoneSince = nil
            return false
        }
        let since = offMicrophoneSince ?? seconds
        offMicrophoneSince = since
        return seconds - since >= Self.endAfter
    }
}
