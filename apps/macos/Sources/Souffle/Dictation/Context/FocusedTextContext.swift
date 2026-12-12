import AppKit
import ApplicationServices
import Carbon
import os
import SouffleCore

/// Ce qui entoure le curseur au moment où la dictée commence.
struct FocusedTextContext: Sendable {
    var appName: String?
    var bundleID: String?
    var textBefore = ""
    var selectedText = ""
    var textAfter = ""
    /// Champ mot de passe ou saisie sécurisée active : on n'y lit rien et on n'y colle rien.
    var isSecure = false
    /// La lecture a dépassé son budget : on ne sait pas si le champ est sécurisé, il faudra revérifier.
    var readTimedOut = false
}

/// Lit le champ focalisé via l'API d'accessibilité, hors du thread principal et dans un budget de temps :
/// une app lente à répondre ne retarde jamais la dictée, qui part alors sans contexte.
enum FocusedTextReader {
    private static let maxCharacters = 500
    private static let messagingTimeout: Float = 0.25

    @MainActor
    static func read(budget: Duration = .milliseconds(300)) async -> FocusedTextContext {
        let app = NSWorkspace.shared.frontmostApplication
        let base = FocusedTextContext(appName: app?.localizedName, bundleID: app?.bundleIdentifier)
        guard AXIsProcessTrusted() else { return base }
        let pid = app?.processIdentifier
        var timedOut = base
        timedOut.readTimedOut = true
        let context = await race(budget: budget, fallback: timedOut) { readText(into: base, pid: pid) }
        if context.readTimedOut { Log.dictation.notice("Context read over budget: dictation continues without context") }
        return context
    }

    /// Le champ focalisé est-il sécurisé ? `nil` si l'app n'a pas répondu dans le budget.
    @MainActor
    static func focusedFieldIsSecure(budget: Duration = .milliseconds(300)) async -> Bool? {
        guard AXIsProcessTrusted() else { return nil }
        let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier
        return await race(budget: budget, fallback: nil) { () -> Bool? in
            if IsSecureEventInputEnabled() { return true }
            return focusedElement(pid: pid).map(isSecure) ?? false
        }
    }

    /// Lance `work` hors du thread principal et rend son résultat, ou `fallback` si le budget est dépassé.
    /// L'appel AX qui traîne finit seul en arrière-plan (borné par le timeout de messagerie) ; son résultat est ignoré.
    private static func race<T: Sendable>(budget: Duration, fallback: T, work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            let resumed = OSAllocatedUnfairLock(initialState: false)
            let finish: @Sendable (T) -> Void = { value in
                let first = resumed.withLock { done in
                    defer { done = true }
                    return !done
                }
                if first { continuation.resume(returning: value) }
            }
            Task.detached(priority: .userInitiated) { finish(work()) }
            Task.detached {
                try? await Task.sleep(for: budget)
                finish(fallback)
            }
        }
    }

    // MARK: - Lecture AX (thread quelconque)

    private static func readText(into base: FocusedTextContext, pid: pid_t?) -> FocusedTextContext {
        var context = base
        if IsSecureEventInputEnabled() {
            context.isSecure = true
            return context
        }
        guard let element = focusedElement(pid: pid) else { return context }
        if isSecure(element) {
            context.isSecure = true
            return context
        }
        guard let value = stringAttribute(element, kAXValueAttribute), let range = selectedRange(element) else { return context }

        let text = value as NSString
        let location = min(max(range.location, 0), text.length)
        let length = min(max(range.length, 0), text.length - location)
        let beforeStart = max(0, location - maxCharacters)
        let afterEnd = min(text.length, location + length + maxCharacters)
        context.textBefore = text.substring(with: NSRange(location: beforeStart, length: location - beforeStart))
        context.selectedText = text.substring(with: NSRange(location: location, length: length))
        context.textAfter = text.substring(with: NSRange(location: location + length, length: afterEnd - location - length))
        return context
    }

    private static func focusedElement(pid: pid_t?) -> AXUIElement? {
        let systemWide = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(systemWide, messagingTimeout)
        if let element = elementAttribute(systemWide, kAXFocusedUIElementAttribute) {
            return element
        }
        // Repli : l'app au premier plan, utile quand le system-wide ne répond pas.
        guard let pid else { return nil }
        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, messagingTimeout)
        return elementAttribute(appElement, kAXFocusedUIElementAttribute)
    }

    private static func isSecure(_ element: AXUIElement) -> Bool {
        stringAttribute(element, kAXSubroleAttribute) == (kAXSecureTextFieldSubrole as String)
    }

    private static func isSearchField(_ element: AXUIElement) -> Bool {
        stringAttribute(element, kAXSubroleAttribute) == (kAXSearchFieldSubrole as String)
    }

    private static func elementAttribute(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    private static func stringAttribute(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value as? String
    }

    private static func selectedRange(_ element: AXUIElement) -> CFRange? {
        var range = CFRange()
        guard let value = axValueAttribute(element, kAXSelectedTextRangeAttribute),
              AXValueGetValue(value, .cfRange, &range) else { return nil }
        return range
    }

    private static func axValueAttribute(_ element: AXUIElement, _ attribute: String) -> AXValue? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        return (value as! AXValue)
    }
}

/// Le champ lu pour la correction en direct : une fenêtre de texte autour du curseur, et où poser la suggestion.
/// Rectangles en coordonnées d'accessibilité (origine en haut à gauche de l'écran principal).
struct CorrectionField: Sendable {
    var snapshot: FieldSnapshot
    var caretRect: CGRect?
    var elementFrame: CGRect?
}

extension FocusedTextReader {
    /// Lit le champ focalisé pour la correction en direct, avec les mêmes garanties que la lecture de la dictée
    /// (hors du thread principal, budget, timeout de messagerie). nil : pas de champ texte, champ mot de passe,
    /// saisie sécurisée, champ de recherche, champ d'une autre app que celle au premier plan, ou budget dépassé.
    @MainActor
    static func readField(window: Int = 2000, budget: Duration = .milliseconds(300)) async -> CorrectionField? {
        guard AXIsProcessTrusted(), let app = NSWorkspace.shared.frontmostApplication else { return nil }
        let pid = app.processIdentifier
        let bundleID = app.bundleIdentifier
        return await race(budget: budget, fallback: nil) { readCorrectionField(pid: pid, bundleID: bundleID, window: window) }
    }

    // MARK: - Lecture AX (thread quelconque)

    private static func readCorrectionField(pid: pid_t, bundleID: String?, window: Int) -> CorrectionField? {
        // Saisie sécurisée et champ mot de passe d'abord : rien d'autre n'est lu.
        guard !IsSecureEventInputEnabled(), let element = focusedElement(pid: pid), !isSecure(element) else { return nil }
        // Le focus peut être dans le panneau d'une autre app (gestionnaire de mots de passe) : les règles par app
        // ont été vérifiées sur l'app au premier plan, seul son champ est lu.
        guard processID(of: element) == pid, !isSearchField(element) else { return nil }
        guard let value = stringAttribute(element, kAXValueAttribute), let selection = selectedRange(element) else { return nil }

        let snapshot = FieldSnapshot(bundleID: bundleID, fieldID: Int(bitPattern: CFHash(element)), value: value,
                                     cursorUTF16: selection.location, window: window)
        return CorrectionField(snapshot: snapshot,
                               caretRect: caretRect(element, selection: selection, length: (value as NSString).length),
                               elementFrame: frame(of: element))
    }

    private static func processID(of element: AXUIElement) -> pid_t? {
        var pid: pid_t = 0
        return AXUIElementGetPid(element, &pid) == .success ? pid : nil
    }

    /// L'accessibilité refuse souvent une plage vide : la sélection si elle existe, sinon le caractère qui suit le
    /// curseur, sinon celui qui le précède (curseur en fin de texte).
    private static func caretRect(_ element: AXUIElement, selection: CFRange, length: Int) -> CGRect? {
        if selection.length > 0 { return bounds(element, selection) }
        if selection.location < length, let next = bounds(element, CFRange(location: selection.location, length: 1)) {
            return next
        }
        guard selection.location > 0 else { return nil }
        return bounds(element, CFRange(location: min(selection.location, length) - 1, length: 1))
    }

    private static func bounds(_ element: AXUIElement, _ range: CFRange) -> CGRect? {
        var range = range
        guard let parameter = AXValueCreate(.cfRange, &range) else { return nil }
        var value: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(element, kAXBoundsForRangeParameterizedAttribute as CFString,
                                                         parameter, &value) == .success,
              let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var rect = CGRect.zero
        guard AXValueGetValue(value as! AXValue, .cgRect, &rect) else { return nil }
        return rect
    }

    private static func frame(of element: AXUIElement) -> CGRect? {
        var origin = CGPoint.zero
        var size = CGSize.zero
        guard let position = axValueAttribute(element, kAXPositionAttribute), AXValueGetValue(position, .cgPoint, &origin),
              let extent = axValueAttribute(element, kAXSizeAttribute), AXValueGetValue(extent, .cgSize, &size) else {
            return nil
        }
        return CGRect(origin: origin, size: size)
    }
}
