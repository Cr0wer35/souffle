import AppKit
import Carbon

/// Insère du texte au curseur : presse-papier + Cmd+V synthétique, puis restauration du presse-papier.
@MainActor
enum PasteInserter {
    /// Signe les événements clavier envoyés par Souffle (champ `eventSourceUserData`), pour que la
    /// détection de fn ignore son propre Cmd+V au lieu de le prendre pour une frappe de l'utilisateur.
    static let syntheticEventMarker: Int64 = 0x534F_5546 // « SOUF »

    /// Saisie sécurisée active (champ mot de passe, fenêtre de verrouillage) : ne jamais coller.
    static var isSecureInputActive: Bool { IsSecureEventInputEnabled() }

    private static let transientType = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")
    private static let restoreDelay: Duration = .milliseconds(500)

    static func insert(_ text: String) async {
        let pasteboard = NSPasteboard.general
        let snapshot = snapshotItems(of: pasteboard)

        pasteboard.clearContents()
        pasteboard.declareTypes([.string, transientType], owner: nil)
        pasteboard.setString(text, forType: .string)
        pasteboard.setData(Data(), forType: transientType)
        let ourChangeCount = pasteboard.changeCount

        await waitForModifiersReleased()
        postPaste()

        try? await Task.sleep(for: restoreDelay)
        // On ne restaure que si personne n'a copié autre chose entre-temps.
        guard pasteboard.changeCount == ourChangeCount else { return }
        pasteboard.clearContents()
        if !snapshot.isEmpty {
            pasteboard.writeObjects(snapshot)
        }
    }

    private static func snapshotItems(of pasteboard: NSPasteboard) -> [NSPasteboardItem] {
        (pasteboard.pasteboardItems ?? []).map { item in
            let copy = NSPasteboardItem()
            for type in item.types {
                if let data = item.data(forType: type) {
                    copy.setData(data, forType: type)
                }
            }
            return copy
        }
    }

    /// fn ou Cmd encore enfoncés fausseraient le raccourci collé.
    private static func waitForModifiersReleased() async {
        let blocking: CGEventFlags = [.maskSecondaryFn, .maskCommand, .maskAlternate, .maskControl, .maskShift]
        for _ in 0..<30 {
            if CGEventSource.flagsState(.combinedSessionState).intersection(blocking).isEmpty { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    private static func postPaste() {
        let source = CGEventSource(stateID: .combinedSessionState)
        let keyCode = vKeyCode()
        let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true)
        let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
        down?.flags = .maskCommand
        up?.flags = .maskCommand
        down?.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)
        up?.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)
        down?.post(tap: .cgAnnotatedSessionEventTap)
        up?.post(tap: .cgAnnotatedSessionEventTap)
    }

    /// Code de la touche qui produit « v » dans la disposition clavier courante (Dvorak, Bépo…).
    private static func vKeyCode() -> CGKeyCode {
        let fallback = CGKeyCode(kVK_ANSI_V)
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let rawLayout = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return fallback }
        let layoutData = Unmanaged<CFData>.fromOpaque(rawLayout).takeUnretainedValue() as Data

        return layoutData.withUnsafeBytes { buffer -> CGKeyCode in
            guard let layout = buffer.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return fallback }
            for code in 0..<128 {
                var deadKeyState: UInt32 = 0
                var length = 0
                var chars = [UniChar](repeating: 0, count: 4)
                let status = UCKeyTranslate(
                    layout, UInt16(code), UInt16(kUCKeyActionDown), 0, UInt32(LMGetKbdType()),
                    OptionBits(kUCKeyTranslateNoDeadKeysBit), &deadKeyState, chars.count, &length, &chars
                )
                if status == noErr, length == 1, chars[0] == UniChar(("v" as Unicode.Scalar).value) {
                    return CGKeyCode(code)
                }
            }
            return fallback
        }
    }
}
