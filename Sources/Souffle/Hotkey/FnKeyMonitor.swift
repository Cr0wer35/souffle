import AppKit
import CoreGraphics

/// Détecte fn maintenu (push-to-talk) et fn + espace (mains libres) via un CGEventTap.
/// Le tap est ajouté à la run loop principale : ses rappels arrivent sur le main thread.
@MainActor
final class FnKeyMonitor {
    enum Event {
        case pressed
        case released
        case handsFreeLocked
    }

    private static let functionKeyCode: Int64 = 63
    private static let spaceKeyCode: Int64 = 49

    private let onEvent: (Event) -> Void
    private var tap: CFMachPort?
    private var fnDown = false
    private var handsFree = false

    init(onEvent: @escaping (Event) -> Void) {
        self.onEvent = onEvent
    }

    /// Renvoie false si le tap n'a pas pu être créé (Accessibilité pas encore accordée).
    @discardableResult
    func start() -> Bool {
        guard tap == nil else { return true }
        let mask = (1 << CGEventType.flagsChanged.rawValue) | (1 << CGEventType.keyDown.rawValue)
        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let monitor = Unmanaged<FnKeyMonitor>.fromOpaque(refcon).takeUnretainedValue()
            // CGEvent n'est pas Sendable : on n'en passe que des valeurs au code isolé sur le main actor.
            let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
            let flags = event.flags
            let swallow = MainActor.assumeIsolated { monitor.handle(type: type, keyCode: keyCode, flags: flags) }
            return swallow ? nil : Unmanaged.passUnretained(event)
        }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: CGEventMask(mask),
            callback: callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        return true
    }

    /// Termine une dictée mains libres lancée par fn + espace.
    func endHandsFree() {
        handsFree = false
    }

    /// Renvoie true si l'événement doit être avalé (ne pas atteindre l'app cible).
    private func handle(type: CGEventType, keyCode: Int64, flags: CGEventFlags) -> Bool {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            // macOS coupe un tap trop lent : on le réactive aussitôt.
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        case .flagsChanged:
            handleFlagsChanged(keyCode: keyCode, flags: flags)
            return false
        case .keyDown:
            return handleKeyDown(keyCode: keyCode)
        default:
            return false
        }
    }

    private func handleFlagsChanged(keyCode: Int64, flags: CGEventFlags) {
        guard keyCode == Self.functionKeyCode else { return }
        let isDown = flags.contains(.maskSecondaryFn)
        guard isDown != fnDown else { return }
        fnDown = isDown

        if isDown {
            if handsFree {
                handsFree = false
                onEvent(.released)
            } else {
                onEvent(.pressed)
            }
        } else if !handsFree {
            onEvent(.released)
        }
    }

    private func handleKeyDown(keyCode: Int64) -> Bool {
        guard fnDown, !handsFree, keyCode == Self.spaceKeyCode else { return false }
        handsFree = true
        onEvent(.handsFreeLocked)
        return true // l'espace ne doit pas arriver dans l'app cible
    }
}
