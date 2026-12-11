import AppKit
import ApplicationServices
import Carbon

/// Ce qui entoure le curseur au moment où la dictée commence.
struct FocusedTextContext: Sendable {
    var appName: String?
    var bundleID: String?
    var textBefore = ""
    var selectedText = ""
    var textAfter = ""

    static let empty = FocusedTextContext()
}

/// Lit le champ focalisé via l'API d'accessibilité. Ne lit jamais un champ sécurisé.
@MainActor
enum FocusedTextReader {
    private static let maxCharacters = 500

    static func read() -> FocusedTextContext {
        let app = NSWorkspace.shared.frontmostApplication
        var context = FocusedTextContext(appName: app?.localizedName, bundleID: app?.bundleIdentifier)

        guard AXIsProcessTrusted(), !IsSecureEventInputEnabled() else { return context }
        guard let element = focusedElement(pid: app?.processIdentifier), !isSecure(element) else { return context }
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
        AXUIElementSetMessagingTimeout(systemWide, 0.25)
        if let element = elementAttribute(systemWide, kAXFocusedUIElementAttribute) {
            return element
        }
        // Repli : l'app au premier plan, utile quand le system-wide ne répond pas.
        guard let pid else { return nil }
        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, 0.25)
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
