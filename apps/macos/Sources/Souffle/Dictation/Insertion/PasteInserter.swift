import AppKit
import Carbon
import SouffleCore

/// Insère du texte au curseur : presse-papier + Cmd+V synthétique, puis restauration du presse-papier.
/// Sait aussi copier la sélection (Cmd+C synthétique) pour les apps qui ne l'exposent pas à l'Accessibilité.
@MainActor
enum PasteInserter {
    /// Saisie sécurisée active (champ mot de passe, fenêtre de verrouillage) : ne jamais coller.
    static var isSecureInputActive: Bool { IsSecureEventInputEnabled() }

    private static let transientType = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")
    private static let restoreDelay: Duration = .milliseconds(500)
    private static var before = ClipboardBefore<[NSPasteboardItem]>()

    /// Un collage préparé : le texte est déjà dans le presse-papier, le contenu d'avant gardé pour le restaurer.
    /// Préparer avant de sélectionner laisse le moins de temps possible entre la sélection et Cmd+V.
    struct Prepared {
        fileprivate let snapshot: [NSPasteboardItem]
        fileprivate let changeCount: Int
        fileprivate let keepsText: Bool
    }

    /// `keepingInClipboard` : le texte reste dans le presse-papier (et dans l'historique d'un gestionnaire de
    /// presse-papier) ; sinon il y est marqué temporaire et le presse-papier d'avant est restauré.
    static func insert(_ text: String, keepingInClipboard: Bool) async {
        let prepared = prepare(text, keepingInClipboard: keepingInClipboard)
        await waitForModifiersReleased()
        paste(prepared)
    }

    /// Met le texte dans le presse-papier, sans rien coller : suivre de `paste` ou de `discard`.
    static func prepare(_ text: String, keepingInClipboard: Bool) -> Prepared {
        let pasteboard = NSPasteboard.general
        let snapshot = keepingInClipboard ? [] : before.contents(at: pasteboard.changeCount) { snapshotItems(of: pasteboard) }

        pasteboard.clearContents()
        pasteboard.declareTypes(keepingInClipboard ? [.string] : [.string, transientType], owner: nil)
        pasteboard.setString(text, forType: .string)
        if !keepingInClipboard {
            pasteboard.setData(Data(), forType: transientType)
            before.wrote(over: snapshot, changeCount: pasteboard.changeCount)
        }
        return Prepared(snapshot: snapshot, changeCount: pasteboard.changeCount, keepsText: keepingInClipboard)
    }

    /// Cmd+V, sauf si `shouldPaste` (consulté juste avant) dit non : rien n'est alors collé et le presse-papier
    /// d'avant revient aussitôt. Renvoie vrai si Cmd+V est parti.
    @discardableResult
    static func paste(_ prepared: Prepared, if shouldPaste: () -> Bool = { true }) -> Bool {
        guard shouldPaste() else {
            discard(prepared)
            return false
        }
        postShortcut(character: "v")
        guard !prepared.keepsText else { return true }

        // Le texte est collé : on rend la main tout de suite (coche, délai mesuré) et on restaure
        // le presse-papier plus tard, quand l'app a lu son contenu.
        Task { @MainActor in
            try? await Task.sleep(for: restoreDelay)
            restore(prepared.snapshot, ifUnchangedSince: prepared.changeCount)
        }
        return true
    }

    /// Rien ne sera collé : le presse-papier d'avant revient aussitôt.
    static func discard(_ prepared: Prepared) {
        guard !prepared.keepsText else { return }
        restore(prepared.snapshot, ifUnchangedSince: prepared.changeCount)
    }

    /// On ne restaure que si personne n'a copié autre chose entre-temps.
    private static func restore(_ snapshot: [NSPasteboardItem], ifUnchangedSince changeCount: Int) {
        let pasteboard = NSPasteboard.general
        guard pasteboard.changeCount == changeCount else { return }
        before.forget()
        pasteboard.clearContents()
        if !snapshot.isEmpty {
            pasteboard.writeObjects(snapshot)
        }
    }

    /// Copie la sélection de l'app au premier plan, puis rend au presse-papier son contenu d'avant.
    /// Renvoie "" si l'app n'a rien copié dans le délai.
    static func copySelection() async -> String {
        let pasteboard = NSPasteboard.general
        let snapshot = snapshotItems(of: pasteboard)
        let before = pasteboard.changeCount

        await waitForModifiersReleased()
        postShortcut(character: "c")
        for _ in 0..<25 where pasteboard.changeCount == before {
            try? await Task.sleep(for: .milliseconds(20))
        }
        guard pasteboard.changeCount != before else {
            restoreAfterLateCopy(snapshot, changeCountBefore: before)
            return ""
        }
        let copied = pasteboard.string(forType: .string) ?? ""
        pasteboard.clearContents()
        if !snapshot.isEmpty {
            pasteboard.writeObjects(snapshot)
        }
        return copied
    }

    /// Une app lente peut copier après le délai : si c'est la seule copie survenue, on rend le presse-papier d'avant.
    private static func restoreAfterLateCopy(_ snapshot: [NSPasteboardItem], changeCountBefore: Int) {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            let pasteboard = NSPasteboard.general
            guard pasteboard.changeCount == changeCountBefore + 1 else { return }
            pasteboard.clearContents()
            if !snapshot.isEmpty { pasteboard.writeObjects(snapshot) }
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

    /// fn ou Cmd encore enfoncés fausseraient le raccourci collé. 300 ms au plus.
    static func waitForModifiersReleased() async {
        let blocking: CGEventFlags = [.maskSecondaryFn, .maskCommand, .maskAlternate, .maskControl, .maskShift]
        for _ in 0..<30 {
            if CGEventSource.flagsState(.combinedSessionState).intersection(blocking).isEmpty { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    /// Cmd + `character`, signé (`SyntheticEvent.marker`) pour que la détection de fn ignore ce Cmd+V.
    private static func postShortcut(character: Character) {
        let source = CGEventSource(stateID: .combinedSessionState)
        let keyCode = keyCode(for: character)
        let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true)
        let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
        down?.flags = .maskCommand
        up?.flags = .maskCommand
        down?.setIntegerValueField(.eventSourceUserData, value: SyntheticEvent.marker)
        up?.setIntegerValueField(.eventSourceUserData, value: SyntheticEvent.marker)
        down?.post(tap: .cgAnnotatedSessionEventTap)
        up?.post(tap: .cgAnnotatedSessionEventTap)
    }

    /// Code de la touche qui produit `character` dans la disposition clavier courante (Dvorak, Bépo…).
    static func keyCode(for character: Character) -> CGKeyCode {
        let fallback = CGKeyCode(character == "c" ? kVK_ANSI_C : kVK_ANSI_V)
        let target = UniChar(character.unicodeScalars.first?.value ?? 0)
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
                if status == noErr, length == 1, chars[0] == target {
                    return CGKeyCode(code)
                }
            }
            return fallback
        }
    }
}
