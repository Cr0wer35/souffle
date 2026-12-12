import AppKit
import ApplicationServices
import Carbon
import os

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
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var range = CFRange()
        guard AXValueGetValue(value as! AXValue, .cfRange, &range) else { return nil }
        return range
    }
}
