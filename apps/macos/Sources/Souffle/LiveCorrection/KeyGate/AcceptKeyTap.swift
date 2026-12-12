import CoreGraphics
import Foundation
import os
import SouffleCore

/// Le seul endroit où Souffle peut avaler une touche : Tab seul, pendant qu'une suggestion est affichée.
///
/// Ce qui le sépare du tap qui avait figé le Mac le 2026-12-11 (voir tasks/live-correction/plan.md) :
/// - son propre thread et sa propre boucle : le thread principal n'est jamais sur le chemin d'une touche ;
/// - créé au premier armement, actif seulement pendant un bail de quelques centaines de millisecondes,
///   coupé par son propre thread à l'échéance : un thread principal bloqué ne laisse aucun tap actif ;
/// - `keyDown` seulement, un rappel qui lit une échéance et répond ;
/// - jamais réactivé après un dépassement de délai : abandonné, et le propriétaire le mémorise.
@MainActor
final class AcceptKeyTap {
    enum GiveUpReason: String, Sendable {
        case timeout
        case userInput = "user-input"
        /// `CGEvent.tapCreate` a échoué : pas de tap, le geste ⌥ droite reste.
        case unavailable
    }

    private let onAccept: @MainActor @Sendable (Double) -> Void
    private let onGiveUp: @MainActor () -> Void
    private let callback: CGEventTapCallBack
    private var state: TapState?
    private var isStopped = false
    /// Fin du dernier bail demandé (le rappel remet la sienne à zéro dès qu'il avale un Tab).
    private var leaseEndNanos: UInt64 = 0
    private(set) var givenUpReason: GiveUpReason?

    /// `onAccept` reçoit l'instant où Tab a été avalé, en secondes depuis le démarrage.
    convenience init(onAccept: @escaping @MainActor @Sendable (Double) -> Void, onGiveUp: @escaping @MainActor () -> Void) {
        self.init(onAccept: onAccept, onGiveUp: onGiveUp, callback: AcceptKeyTap.callback)
    }

    /// `callback` : la sonde de test seule en passe un autre ; le rappel de production n'a aucune branche de test.
    init(onAccept: @escaping @MainActor @Sendable (Double) -> Void, onGiveUp: @escaping @MainActor () -> Void,
         callback: CGEventTapCallBack) {
        self.onAccept = onAccept
        self.onGiveUp = onGiveUp
        self.callback = callback
    }

    /// Le tap existe (créé, pas encore arrêté ni abandonné), actif ou non.
    var exists: Bool { state != nil && !isStopped && givenUpReason == nil }

    /// Tab sera avalé jusqu'à `untilNanos` (`CLOCK_UPTIME_RAW`). Le premier appel crée le thread et le tap.
    func arm(untilNanos: UInt64) {
        guard !isStopped, givenUpReason == nil else { return }
        leaseEndNanos = untilNanos
        let state = self.state ?? start()
        state.request({ $0.armedUntilNanos = untilNanos }, then: { $0.applyLease() })
    }

    func disarm() {
        leaseEndNanos = min(leaseEndNanos, Self.nowNanos())
        state?.request({ $0.armedUntilNanos = 0 }, then: { $0.applyLease() })
    }

    /// Détruit le tap et termine son thread. Pour en avoir un autre, créer un nouvel `AcceptKeyTap`.
    func stop() {
        isStopped = true
        state?.request({ $0.armedUntilNanos = 0; $0.stopRequested = true }, then: { $0.tearDown() })
    }

    func stats() -> TapStats {
        state?.shared.withLockUnchecked { $0.stats } ?? TapStats()
    }

    /// Un bail couvrait-il cet instant (secondes depuis le démarrage) ? Diagnostic seulement.
    func wasArmed(atSeconds time: Double) -> Bool {
        UInt64(max(time, 0) * 1e9) < leaseEndNanos
    }

    /// Rend à l'app un Tab avalé qui n'a rien accepté. Posté au niveau de session annoté, après les taps de session,
    /// et signé : ni ce tap ni l'observateur passif ne le reprennent (`AcceptKeyRule` laisse passer la marque).
    static func replayTab() {
        let source = CGEventSource(stateID: .combinedSessionState)
        for isDown in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(AcceptKeyRule.tabKeyCode), keyDown: isDown)
            event?.flags = []
            event?.setIntegerValueField(.eventSourceUserData, value: SyntheticEvent.marker)
            event?.post(tap: .cgAnnotatedSessionEventTap)
        }
    }

    nonisolated static func nowNanos() -> UInt64 {
        clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
    }

    private func start() -> TapState {
        let state = TapState(callback: callback, onAccept: onAccept, onGiveUp: { [weak self] reason in
            self?.didGiveUp(reason)
        })
        self.state = state
        let thread = Thread { state.run() }
        thread.name = "Souffle live-correction key tap"
        thread.qualityOfService = .userInteractive
        thread.start()
        return state
    }

    private func didGiveUp(_ reason: GiveUpReason) {
        guard givenUpReason == nil, !isStopped else { return }
        givenUpReason = reason
        onGiveUp()
    }

    /// Rappel C du tap, sur le thread du tap. Ne journalise rien, ne lit rien d'autre que l'échéance.
    nonisolated static let callback: CGEventTapCallBack = { _, type, event, refcon in
        guard let refcon else { return Unmanaged.passUnretained(event) }
        let state = Unmanaged<TapState>.fromOpaque(refcon).takeUnretainedValue()
        switch type {
        case .keyDown:
            if state.swallows(event) { return nil }
        case .tapDisabledByTimeout:
            state.systemDisabled(.timeout)
        case .tapDisabledByUserInput:
            state.systemDisabled(.userInput)
        default:
            break
        }
        return Unmanaged.passUnretained(event)
    }
}

/// Compteurs du tap. Taille fixe : les mettre à jour dans le rappel n'alloue rien.
struct TapStats: Sendable {
    var events = 0
    var swallowed = 0
    var passed = 0
    /// Désactivations par macOS (délai dépassé, saisie sécurisée…), pas les coupures à la fin d'un bail.
    var disables = 0
    /// Les mêmes, par raison : un dépassement de délai, une saisie coupée pendant que nous tenions le tap actif,
    /// une saisie coupée alors que notre bail l'avait déjà coupé (sans effet).
    var disablesTimeout = 0
    var disablesInputWhileOn = 0
    var disablesInputWhileOff = 0
    var callbackBuckets = LatencyBuckets(limitsNanos: (10_000, 50_000, 100_000, 500_000, 1_000_000))
    /// Écart entre l'horodatage de l'événement et son arrivée dans le rappel. Diagnostic seulement.
    var arrivalBuckets = LatencyBuckets(limitsNanos: (100_000, 500_000, 1_000_000, 5_000_000, 20_000_000))
    var maxCallbackNanos: UInt64 = 0

    mutating func record(swallowed isSwallowed: Bool, callbackNanos: UInt64, arrivalNanos: UInt64) {
        events += 1
        if isSwallowed { swallowed += 1 } else { passed += 1 }
        callbackBuckets.add(callbackNanos)
        arrivalBuckets.add(arrivalNanos)
        maxCallbackNanos = max(maxCallbackNanos, callbackNanos)
    }

    /// Comptes seulement : ni touche, ni texte.
    var logFields: String {
        let cb = callbackBuckets.counts
        let arr = arrivalBuckets.counts
        return "events=\(events) swallowed=\(swallowed) passed=\(passed) disables=\(disables)"
            + " disTimeout=\(disablesTimeout) disInputOn=\(disablesInputWhileOn) disInputOff=\(disablesInputWhileOff)"
            + " cb10us=\(cb.0) cb50us=\(cb.1) cb100us=\(cb.2) cb500us=\(cb.3) cb1ms=\(cb.4) cbOver=\(cb.5)"
            + " maxUs=\(maxCallbackNanos / 1_000)"
            + " arr100us=\(arr.0) arr500us=\(arr.1) arr1ms=\(arr.2) arr5ms=\(arr.3) arr20ms=\(arr.4) arrOver=\(arr.5)"
    }
}

/// Six seaux de durées : sous chacune des cinq bornes, puis le reste.
struct LatencyBuckets: Sendable {
    let limitsNanos: (UInt64, UInt64, UInt64, UInt64, UInt64)
    private(set) var counts = (0, 0, 0, 0, 0, 0)

    mutating func add(_ nanos: UInt64) {
        if nanos < limitsNanos.0 {
            counts.0 += 1
        } else if nanos < limitsNanos.1 {
            counts.1 += 1
        } else if nanos < limitsNanos.2 {
            counts.2 += 1
        } else if nanos < limitsNanos.3 {
            counts.3 += 1
        } else if nanos < limitsNanos.4 {
            counts.4 += 1
        } else {
            counts.5 += 1
        }
    }
}

/// L'état du tap. Les champs de `shared` passent par un verrou ; le reste n'est touché que sur le thread du tap.
/// Sert de `refcon` au rappel : le bloc du thread le retient jusqu'à la sortie de sa boucle.
private final class TapState: @unchecked Sendable {
    struct Shared {
        var armedUntilNanos: UInt64 = 0
        var stopRequested = false
        /// Boucle du thread, publiée une fois le tap créé ; le principal y poste ses demandes.
        var runLoop: CFRunLoop?
        var stats = TapStats()
    }

    /// Intervalle du minuteur de bail entre deux échéances : il est reprogrammé à chaque bail.
    private static let idleTimerInterval: CFTimeInterval = 365 * 24 * 3600

    let shared = OSAllocatedUnfairLock(uncheckedState: Shared())
    private let callback: CGEventTapCallBack
    private let onAccept: @MainActor @Sendable (Double) -> Void
    private let onGiveUp: @MainActor @Sendable (AcceptKeyTap.GiveUpReason) -> Void

    // Thread du tap seulement.
    private var port: CFMachPort?
    private var source: CFRunLoopSource?
    private var leaseTimer: CFRunLoopTimer?
    private var health = TapHealth()
    private var isGivingUp = false
    /// Vrai quand c'est nous qui avons allumé le tap. Allumé par nous mais trouvé éteint : macOS l'a coupé
    /// et son message n'est pas encore arrivé (ou s'est perdu). Jamais réactivé dans ce cas.
    private var enabledByUs = false

    init(callback: CGEventTapCallBack, onAccept: @escaping @MainActor @Sendable (Double) -> Void,
         onGiveUp: @escaping @MainActor @Sendable (AcceptKeyTap.GiveUpReason) -> Void) {
        self.callback = callback
        self.onAccept = onAccept
        self.onGiveUp = onGiveUp
    }

    // MARK: Thread principal

    /// Met à jour l'état partagé, puis fait exécuter `work` sur le thread du tap, sans l'attendre.
    /// Si le thread démarre encore, il lira l'état partagé lui-même une fois prêt.
    func request(_ update: (inout Shared) -> Void, then work: @escaping (TapState) -> Void) {
        let loop = shared.withLockUnchecked { shared -> CFRunLoop? in
            update(&shared)
            return shared.runLoop
        }
        guard let loop else { return }
        CFRunLoopPerformBlock(loop, CFRunLoopMode.commonModes.rawValue) { work(self) }
        CFRunLoopWakeUp(loop)
    }

    // MARK: Thread du tap

    func run() {
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                           eventsOfInterest: CGEventMask(1) << CGEventType.keyDown.rawValue,
                                           callback: callback, userInfo: Unmanaged.passUnretained(self).toOpaque()) else {
            report(.unavailable)
            return
        }
        // Créé actif : coupé aussitôt, il ne s'active que pendant un bail.
        CGEvent.tapEnable(tap: port, enable: false)
        let loop = CFRunLoopGetCurrent()
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(loop, source, .commonModes)
        let timer = CFRunLoopTimerCreateWithHandler(kCFAllocatorDefault, CFAbsoluteTimeGetCurrent() + Self.idleTimerInterval,
                                                    Self.idleTimerInterval, 0, 0) { [unowned self] _ in applyLease() }
        CFRunLoopAddTimer(loop, timer, .commonModes)
        self.port = port
        self.source = source
        leaseTimer = timer

        let stopRequested = shared.withLockUnchecked { shared -> Bool in
            shared.runLoop = loop
            return shared.stopRequested
        }
        guard !stopRequested else { return tearDown() }
        applyLease()
        CFRunLoopRun()
    }

    /// Actif tant que le bail court, coupé sinon. Le minuteur rappelle cette fonction à l'échéance :
    /// si le principal ne renouvelle plus le bail, c'est ici que le tap se coupe.
    func applyLease() {
        guard let port, let leaseTimer, !isGivingUp else { return }
        let now = AcceptKeyTap.nowNanos()
        let until = shared.withLockUnchecked { $0.armedUntilNanos }
        guard now < until else {
            setEnabled(port, false)
            return
        }
        if !CGEvent.tapIsEnabled(tap: port) {
            // Coupé sans que nous l'ayons coupé : traité comme un dépassement de délai, sans réactivation.
            if enabledByUs { return giveUp(.timeout) }
            setEnabled(port, true)
        }
        CFRunLoopTimerSetNextFireDate(leaseTimer, CFAbsoluteTimeGetCurrent() + Double(until - now) / 1e9)
    }

    private func setEnabled(_ port: CFMachPort, _ enabled: Bool) {
        CGEvent.tapEnable(tap: port, enable: enabled)
        enabledByUs = enabled
    }

    /// Dans le rappel : une échéance lue, une règle pure, des compteurs. Ni journal, ni AX.
    func swallows(_ event: CGEvent) -> Bool {
        let start = AcceptKeyTap.nowNanos()
        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        let flags = event.flags.rawValue
        let isAutorepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
        let sourceUserData = event.getIntegerValueField(.eventSourceUserData)
        let swallow = shared.withLockUnchecked { shared -> Bool in
            let decision = AcceptKeyRule.decide(keyCode: keyCode, flags: flags, isAutorepeat: isAutorepeat,
                                                sourceUserData: sourceUserData, nowNanos: start,
                                                armedUntilNanos: shared.armedUntilNanos)
            guard decision == .swallow else { return false }
            shared.armedUntilNanos = 0 // un seul Tab par bail
            return true
        }
        if swallow {
            let swallowedAt = Double(start) / 1e9
            let onAccept = onAccept
            DispatchQueue.main.async { onAccept(swallowedAt) }
        }
        // Horodatage de l'événement : jamais pour décider, seulement pour le seau d'arrivée.
        let arrival = start > event.timestamp ? start - event.timestamp : 0
        let elapsed = AcceptKeyTap.nowNanos() - start
        shared.withLockUnchecked { $0.stats.record(swallowed: swallow, callbackNanos: elapsed, arrivalNanos: arrival) }
        return swallow
    }

    /// macOS a coupé le tap. Après un dépassement de délai, abandon immédiat ; après une saisie sécurisée,
    /// réactivation seulement si le bail court encore, quelques fois par minute au plus.
    func systemDisabled(_ reason: TapHealth.Reason) {
        guard !isGivingUp else { return }
        // Compté avant tout filtre : au test de charge (S1b), `disables=` doit montrer chaque coupure de macOS,
        // y compris celles qui suivent notre propre fin de bail.
        let wasOn = enabledByUs
        shared.withLockUnchecked {
            $0.stats.disables += 1
            switch reason {
            case .timeout: $0.stats.disablesTimeout += 1
            case .userInput where wasOn: $0.stats.disablesInputWhileOn += 1
            case .userInput: $0.stats.disablesInputWhileOff += 1
            }
        }
        // Déjà coupé par nous (fin de bail) : une coupure « saisie » ne doit pas compter contre le tap.
        // Un dépassement de délai, lui, compte toujours.
        if reason == .userInput, !enabledByUs { return }
        // macOS l'a coupé et nous savons pourquoi : applyLease peut le rallumer si la règle le permet.
        enabledByUs = false
        let now = AcceptKeyTap.nowNanos()
        switch health.disabled(reason, at: Double(now) / 1e9) {
        case .reenableIfArmed:
            applyLease()
        case .giveUp:
            giveUp(reason == .timeout ? .timeout : .userInput)
        }
    }

    private func giveUp(_ reason: AcceptKeyTap.GiveUpReason) {
        isGivingUp = true
        shared.withLockUnchecked { $0.armedUntilNanos = 0 }
        if let port { setEnabled(port, false) }
        // Mémorisé ici, sur le thread du tap (UserDefaults est sûr entre threads) : sans attendre le principal,
        // qui peut être bloqué ou tué avant d'avoir vidé sa file. Un échec à la création n'arrive jamais ici.
        Preferences.liveCorrectionKeyTapDisabled = true
        // Jamais d'invalidation du port dans son propre rappel : le démontage passe par la boucle, juste après.
        let loop = CFRunLoopGetCurrent()
        CFRunLoopPerformBlock(loop, CFRunLoopMode.commonModes.rawValue) { [self] in tearDown() }
        CFRunLoopWakeUp(loop)
        report(reason)
    }

    /// Coupe et détruit le tap, puis arrête la boucle : le thread se termine.
    func tearDown() {
        if let leaseTimer { CFRunLoopTimerInvalidate(leaseTimer) }
        if let port {
            CGEvent.tapEnable(tap: port, enable: false)
            CFMachPortInvalidate(port)
        }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetCurrent(), source, .commonModes) }
        port = nil
        source = nil
        leaseTimer = nil
        shared.withLockUnchecked { $0.runLoop = nil }
        CFRunLoopStop(CFRunLoopGetCurrent())
    }

    private func report(_ reason: AcceptKeyTap.GiveUpReason) {
        let onGiveUp = onGiveUp
        DispatchQueue.main.async { onGiveUp(reason) }
    }
}
