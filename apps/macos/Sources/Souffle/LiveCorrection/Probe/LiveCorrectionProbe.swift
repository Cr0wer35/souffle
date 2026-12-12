#if LIVE_CORRECTION_PROBE
import AppKit
import os
import SouffleCore

/// Sonde du test de charge de la porte des touches (tasks/live-correction/plan.md, « Stress protocol »).
/// Compilée seulement avec `-D LIVE_CORRECTION_PROBE` (`LIVE_CORRECTION_PROBE=1 ./scripts/bundle.sh`) ;
/// make-dmg.sh refuse un binaire qui la contient. Jamais dans un DMG.
@MainActor
final class LiveCorrectionProbe: NSObject {
    private static let lease: UInt64 = 500_000_000
    private static let leaseRefresh: TimeInterval = 0.2
    private static let mainBlock: TimeInterval = 3

    private let tap: () -> AcceptKeyTap?
    private let replaceTap: (CGEventTapCallBack) -> Void
    private let tabsSeen: () -> Int
    private var leaseTimer: Timer?
    private var isBursting = false
    private var status = "Prête"
    private let continuousItem = NSMenuItem(title: "Armer en continu", action: #selector(toggleContinuousArming),
                                            keyEquivalent: "")
    private let countersItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let statusItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")

    /// `replaceTap` recrée le tap avec un autre rappel ; `tabsSeen`, les Tab vus par l'observateur passif.
    init(tap: @escaping () -> AcceptKeyTap?, replaceTap: @escaping (CGEventTapCallBack) -> Void,
         tabsSeen: @escaping () -> Int) {
        self.tap = tap
        self.replaceTap = replaceTap
        self.tabsSeen = tabsSeen
        super.init()
    }

    func makeMenuItem() -> NSMenuItem {
        let menu = NSMenu()
        continuousItem.target = self
        menu.addItem(continuousItem)
        menu.addItem(withTitle: "Rafale (TextEdit, dans 3 s)", action: #selector(startBurst), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Bloquer le thread principal 3 s", action: #selector(blockMainThread), keyEquivalent: "")
            .target = self
        menu.addItem(withTitle: "Callback lent (une fois)", action: #selector(useSlowCallback), keyEquivalent: "").target = self
        menu.addItem(.separator())
        countersItem.isEnabled = false
        statusItem.isEnabled = false
        menu.addItem(countersItem)
        menu.addItem(statusItem)
        let item = NSMenuItem(title: "Sonde de la correction en direct", action: nil, keyEquivalent: "")
        item.submenu = menu
        startCounters()
        return item
    }

    /// L'armement continu est en cours : les Tab avalés servent à la mesure, ils n'acceptent rien.
    var isArmingContinuously: Bool { leaseTimer != nil }

    /// Le tap a avalé un Tab : réarmé aussitôt si l'armement continu est en cours.
    func tabAccepted() {
        if leaseTimer != nil { armOnce() }
    }

    // MARK: Armement

    @objc private func toggleContinuousArming() {
        if leaseTimer == nil { startContinuousArming() } else { stopContinuousArming() }
    }

    private func startContinuousArming() {
        guard leaseTimer == nil else { return }
        armOnce()
        let timer = Timer(timeInterval: Self.leaseRefresh, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.armOnce() }
        }
        RunLoop.main.add(timer, forMode: .common)
        leaseTimer = timer
        continuousItem.state = .on
    }

    private func stopContinuousArming() {
        leaseTimer?.invalidate()
        leaseTimer = nil
        tap()?.disarm()
        continuousItem.state = .off
    }

    private func armOnce() {
        tap()?.arm(untilNanos: AcceptKeyTap.nowNanos() + Self.lease)
    }

    // MARK: Rafale

    @objc private func startBurst() {
        guard !isBursting else { return }
        isBursting = true
        status = "Rafale dans 3 s : cliquez dans le document TextEdit"
        let letterKey = PasteInserter.keyCode(for: "a")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            Thread.sleep(forTimeInterval: Burst.countdown)
            let outcome = Burst.post(letterKey: letterKey)
            DispatchQueue.main.async { self?.burstEnded(outcome) }
        }
    }

    private func burstEnded(_ outcome: String) {
        isBursting = false
        status = outcome
        Log.liveCorrection.info("correction probe burst \(outcome, privacy: .public)")
    }

    // MARK: Thread principal bloqué, rappel lent

    /// Armé juste avant : le bail expire pendant le blocage, et le thread du tap doit couper le tap seul.
    @objc private func blockMainThread() {
        status = "Thread principal bloqué 3 s"
        // Après la fermeture du menu.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            self?.armOnce()
            Thread.sleep(forTimeInterval: Self.mainBlock)
            self?.status = "Prête"
        }
    }

    /// Recrée le tap avec un rappel qui dort 1,5 s au prochain Tab, puis l'arme en continu.
    @objc private func useSlowCallback() {
        stopContinuousArming()
        replaceTap(SlowCallback.callback)
        startContinuousArming()
        status = "Callback lent : appuyez une fois sur Tab dans TextEdit"
    }

    // MARK: Compteurs

    private func startCounters() {
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshCounters() }
        }
        RunLoop.main.add(timer, forMode: .common)
        refreshCounters()
    }

    private func refreshCounters() {
        if let tap = tap() {
            let stats = tap.stats()
            countersItem.title = "Tap : \(stats.events) touches, \(stats.swallowed) Tab avalés, \(stats.disables) coupures, "
                + "max \(stats.maxCallbackNanos / 1_000) µs, Tab vus : \(tabsSeen())"
        } else {
            countersItem.title = "Tap : aucun (touche Tab coupée)"
        }
        statusItem.title = status
    }
}

/// Rafale : 60 lots de 49 `a` puis un Tab, soit 2 940 `a` et 60 Tab, environ 500 touches par seconde.
private enum Burst {
    static let countdown: TimeInterval = 3
    static let batches = 60
    static let batchSize = 50
    static let keyInterval: useconds_t = 2_000
    static let targetBundleID = "com.apple.TextEdit"

    /// Hors du thread principal, au niveau HID : les touches traversent le tap comme celles du clavier.
    /// Abandonne si TextEdit n'est plus au premier plan, vérifié avant chaque lot.
    static func post(letterKey: CGKeyCode) -> String {
        let source = CGEventSource(stateID: .hidSystemState)
        for batch in 0..<batches {
            let frontmost = DispatchQueue.main.sync {
                MainActor.assumeIsolated { NSWorkspace.shared.frontmostApplication?.bundleIdentifier }
            }
            guard frontmost == targetBundleID else { return "aborted batch=\(batch) reason=not-textedit" }
            for index in 0..<batchSize {
                let isLast = index == batchSize - 1
                postKey(isLast ? CGKeyCode(AcceptKeyRule.tabKeyCode) : letterKey, source: source)
                usleep(keyInterval)
            }
        }
        return "done letters=\(batches * (batchSize - 1)) tabs=\(batches)"
    }

    private static func postKey(_ keyCode: CGKeyCode, source: CGEventSource?) {
        for isDown in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: isDown) else { continue }
            event.flags = []
            event.setIntegerValueField(.eventSourceUserData, value: SyntheticEvent.probeMarker)
            event.post(tap: .cghidEventTap)
        }
    }
}

/// Rappel de sonde : dort 1,5 s au premier Tab après sa pose, une seule fois par lancement, puis passe la main
/// au rappel de production. Sert à vérifier que macOS coupe le tap et que Souffle l'abandonne.
private enum SlowCallback {
    static let sleep: useconds_t = 1_500_000
    static let hasSlept = OSAllocatedUnfairLock(initialState: false)

    static let callback: CGEventTapCallBack = { proxy, type, event, refcon in
        if type == .keyDown, event.getIntegerValueField(.keyboardEventKeycode) == AcceptKeyRule.tabKeyCode {
            let alreadySlept = hasSlept.withLock { slept in
                defer { slept = true }
                return slept
            }
            if !alreadySlept { usleep(sleep) }
        }
        return AcceptKeyTap.callback(proxy, type, event, refcon)
    }
}
#endif
