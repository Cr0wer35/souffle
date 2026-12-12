import Carbon
import Foundation

/// Un raccourci déclaré à macOS (`RegisterEventHotKey`) : macOS prévient Souffle quand il est tapé. Souffle n'écoute
/// jamais le clavier pour le trouver, et ne voit aucune autre touche.
@MainActor
final class GlobalHotKey {
    private static let identifier = EventHotKeyID(signature: OSType(0x5346_4C45), id: 1) // « SFLE »

    private let action: () -> Void
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?

    init(action: @escaping () -> Void) {
        self.action = action
    }

    /// Remplace le raccourci actuel. Faux si macOS le refuse : une autre app l'a déjà pris.
    @discardableResult
    func register(_ shortcut: SearchShortcut) -> Bool {
        unregister()
        installHandler()
        var reference: EventHotKeyRef?
        let status = RegisterEventHotKey(shortcut.keyCode, shortcut.modifiers, Self.identifier,
                                         GetApplicationEventTarget(), 0, &reference)
        guard status == noErr, let reference else {
            Log.hotkey.notice("Search shortcut refused by macOS (\(status, privacy: .public)): \(shortcut.rawValue, privacy: .public)")
            return false
        }
        hotKey = reference
        return true
    }

    func unregister() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil
    }

    private func installHandler() {
        guard handler == nil else { return }
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let address = Int(bitPattern: Unmanaged.passUnretained(self).toOpaque())
        let userData = UnsafeMutableRawPointer(bitPattern: address)
        InstallEventHandler(GetApplicationEventTarget(), { _, _, userData in
            // Les événements de l'application arrivent sur le fil principal.
            let address = Int(bitPattern: userData)
            MainActor.assumeIsolated {
                guard let pointer = UnsafeMutableRawPointer(bitPattern: address) else { return }
                Unmanaged<GlobalHotKey>.fromOpaque(pointer).takeUnretainedValue().action()
            }
            return noErr
        }, 1, &type, userData, &handler)
    }
}
