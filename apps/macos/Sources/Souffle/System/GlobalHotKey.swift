import Carbon
import Foundation
import SouffleCore

/// Un raccourci déclaré à macOS (`RegisterEventHotKey`) : macOS prévient Souffle quand il est tapé. Souffle n'écoute
/// jamais le clavier pour le trouver, et ne voit aucune autre touche.
@MainActor
final class GlobalHotKey {
    /// Chaque raccourci de Souffle a son numéro : macOS prévient avec lui.
    enum Purpose: UInt32 {
        case search = 1
        case correction = 2
    }

    nonisolated private static let signature = OSType(0x5346_4C45) // « SFLE »

    private let purpose: Purpose
    private let action: () -> Void
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?

    init(_ purpose: Purpose, action: @escaping () -> Void) {
        self.purpose = purpose
        self.action = action
    }

    /// Remplace le raccourci actuel. Faux si macOS le refuse : une autre app l'a déjà pris.
    @discardableResult
    func register(_ keys: KeyCombination) -> Bool {
        unregister()
        installHandler()
        var reference: EventHotKeyRef?
        let status = RegisterEventHotKey(UInt32(keys.keyCode), keys.carbonModifiers,
                                         EventHotKeyID(signature: Self.signature, id: purpose.rawValue),
                                         GetApplicationEventTarget(), 0, &reference)
        guard status == noErr, let reference else {
            Log.hotkey.notice("Shortcut refused by macOS (\(status, privacy: .public)) purpose=\(self.purpose.rawValue, privacy: .public)")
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
            // Chaque raccourci a son écouteur, et macOS les essaie l'un après l'autre : celui d'un autre lui est rendu.
            guard let id = GlobalHotKey.id(of: event) else { return OSStatus(eventNotHandledErr) }
            // Les événements de l'application arrivent sur le fil principal.
            let address = Int(bitPattern: userData)
            return MainActor.assumeIsolated {
                guard let pointer = UnsafeMutableRawPointer(bitPattern: address) else { return OSStatus(eventNotHandledErr) }
                let hotKey = Unmanaged<GlobalHotKey>.fromOpaque(pointer).takeUnretainedValue()
                guard hotKey.purpose.rawValue == id else { return OSStatus(eventNotHandledErr) }
                hotKey.action()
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
