import Carbon
import Foundation
import SouffleCore

/// La combinaison de la correction, déclarée à macOS (`RegisterEventHotKey`) : macOS prévient Souffle quand il est tapé. Souffle n'écoute
/// jamais le clavier pour le trouver, et ne voit aucune autre touche.
@MainActor
final class GlobalHotKey {
    nonisolated private static let signature = OSType(0x5346_4C45) // « SFLE »
    nonisolated private static let number: UInt32 = 1

    private let action: () -> Void
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?

    init(action: @escaping () -> Void) {
        self.action = action
    }

    /// Remplace le raccourci actuel. Faux si macOS le refuse : une autre app l'a déjà pris.
    @discardableResult
    func register(_ keys: KeyCombination) -> Bool {
        unregister()
        installHandler()
        var reference: EventHotKeyRef?
        let status = RegisterEventHotKey(UInt32(keys.keyCode), keys.carbonModifiers,
                                         EventHotKeyID(signature: Self.signature, id: Self.number),
                                         GetApplicationEventTarget(), 0, &reference)
        guard status == noErr, let reference else {
            Log.hotkey.notice("Shortcut refused by macOS (\(status, privacy: .public))")
            return false
        }
        hotKey = reference
        return true
    }

    /// Les raccourcis de macOS allumés sur ce Mac (captures d'écran, Spotlight, bureaux…) : macOS les laisserait prendre.
    static var usedByMacOS: [KeyCombination] {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr, let entries = list?.takeRetainedValue() as? [[String: Any]] else { return [] }
        return entries.compactMap { entry in
            guard entry[kHISymbolicHotKeyEnabled] as? Bool == true, let code = entry[kHISymbolicHotKeyCode] as? Int,
                  let modifiers = entry[kHISymbolicHotKeyModifiers] as? Int, let keyCode = UInt16(exactly: code) else { return nil }
            return KeyCombination(keyCode: keyCode, modifiers: .init(carbon: UInt32(truncatingIfNeeded: modifiers)), key: "")
        }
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
        InstallEventHandler(GetApplicationEventTarget(), { _, event, userData in
            guard GlobalHotKey.id(of: event) == GlobalHotKey.number else { return OSStatus(eventNotHandledErr) }
            // Les événements de l'application arrivent sur le fil principal.
            let address = Int(bitPattern: userData)
            return MainActor.assumeIsolated {
                guard let pointer = UnsafeMutableRawPointer(bitPattern: address) else { return OSStatus(eventNotHandledErr) }
                Unmanaged<GlobalHotKey>.fromOpaque(pointer).takeUnretainedValue().action()
                return noErr
            }
        }, 1, &type, userData, &handler)
    }

    nonisolated private static func id(of event: EventRef?) -> UInt32? {
        var id = EventHotKeyID()
        let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                                       MemoryLayout<EventHotKeyID>.size, nil, &id)
        return status == noErr && id.signature == signature ? id.id : nil
    }
}
