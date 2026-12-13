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

    fileprivate static func focusedElement(pid: pid_t?) -> AXUIElement? {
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

    fileprivate static func stringAttribute(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value as? String
    }

    fileprivate static func selectedRange(_ element: AXUIElement) -> CFRange? {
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

    /// Relit le champ focalisé pour y appliquer une correction, avec les mêmes contrôles que `readField` :
    /// sa fenêtre de texte, sa longueur, et de quoi y poser la sélection.
    @MainActor
    static func readEditableField(window: Int = 2000, budget: Duration = .milliseconds(300)) async -> EditableField? {
        guard AXIsProcessTrusted(), let app = NSWorkspace.shared.frontmostApplication else { return nil }
        let pid = app.processIdentifier
        let bundleID = app.bundleIdentifier
        return await race(budget: budget, fallback: nil) { () -> EditableField? in
            guard let field = readableField(pid: pid) else { return nil }
            return EditableField(snapshot: field.snapshot(bundleID: bundleID, window: window),
                                 length: (field.value as NSString).length, element: field.element)
        }
    }

    /// Où souligner chaque plage (UTF-16, absolue dans le champ), en coordonnées d'accessibilité, avec les mêmes
    /// contrôles que `readField`, dans la même lecture que la vérification du paragraphe. nil pour le tout si le champ
    /// focalisé n'est plus celui lu (`fieldID`), si `expected` n'y est plus tel quel (les plages ne désignent plus
    /// les mêmes mots) ou si le budget est dépassé ; nil pour une plage que l'accessibilité ne sait pas placer sur
    /// une ligne.
    @MainActor
    static func underlineRects(for ranges: [Range<Int>], in expected: TextBlock, fieldID: Int,
                               budget: Duration = .milliseconds(300)) async -> [CGRect?]? {
        guard AXIsProcessTrusted(), let app = NSWorkspace.shared.frontmostApplication else { return nil }
        let pid = app.processIdentifier
        let bundleID = app.bundleIdentifier
        return await race(budget: budget, fallback: nil) { () -> [CGRect?]? in
            guard let field = readableField(pid: pid), Int(bitPattern: CFHash(field.element)) == fieldID,
                  expected.isUnchanged(in: field.snapshot(bundleID: bundleID, window: 2000)) else { return nil }
            let length = (field.value as NSString).length
            return ranges.map { range in
                guard !range.isEmpty, range.upperBound <= length else { return nil }
                return CorrectionSpan.underlineRect(
                    span: bounds(field.element, CFRange(location: range.lowerBound, length: range.count)),
                    firstCharacter: bounds(field.element, CFRange(location: range.lowerBound, length: 1))
                )
            }
        }
    }

    // MARK: - Lecture AX (thread quelconque)

    /// Un champ que la correction en direct a le droit de lire, lu.
    private struct ReadableField {
        let element: AXUIElement
        let value: String
        let selection: CFRange

        func snapshot(bundleID: String?, window: Int) -> FieldSnapshot {
            FieldSnapshot(bundleID: bundleID, fieldID: Int(bitPattern: CFHash(element)), value: value,
                          cursorUTF16: selection.location, window: window)
        }
    }

    private static func readableField(pid: pid_t) -> ReadableField? {
        // Saisie sécurisée d'abord ; puis le type du champ et son app, avant d'en lire le texte.
        guard !IsSecureEventInputEnabled(), let element = focusedElement(pid: pid),
              FocusedFieldRule.allowsReading(subrole: stringAttribute(element, kAXSubroleAttribute),
                                             elementPID: processID(of: element), frontmostPID: pid) else { return nil }
        guard let value = stringAttribute(element, kAXValueAttribute), let selection = selectedRange(element) else { return nil }
        return ReadableField(element: element, value: value, selection: selection)
    }

    private static func readCorrectionField(pid: pid_t, bundleID: String?, window: Int) -> CorrectionField? {
        guard let field = readableField(pid: pid) else { return nil }
        return CorrectionField(snapshot: field.snapshot(bundleID: bundleID, window: window),
                               caretRect: caretRect(field.element, selection: field.selection,
                                                    length: (field.value as NSString).length),
                               elementFrame: frame(of: field.element))
    }

    fileprivate static func processID(of element: AXUIElement) -> pid_t? {
        var pid: pid_t = 0
        return AXUIElementGetPid(element, &pid) == .success ? pid : nil
    }

    private static func caretRect(_ element: AXUIElement, selection: CFRange, length: Int) -> CGRect? {
        CaretRect.probes(selectionLocation: selection.location, selectionLength: selection.length, textLength: length)
            .lazy
            .compactMap { bounds(element, CFRange(location: $0.lowerBound, length: $0.count)) }
            .first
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

/// Le champ focalisé, relu au moment d'appliquer une correction. Chaque appel AX est borné par le timeout de
/// messagerie : à faire hors du thread principal.
/// `@unchecked Sendable` : un élément d'accessibilité s'utilise depuis n'importe quel thread.
struct EditableField: @unchecked Sendable {
    let snapshot: FieldSnapshot
    /// Longueur UTF-16 du champ entier.
    let length: Int
    fileprivate let element: AXUIElement

    /// Demande cette sélection. L'app peut la poser en retard, ou ailleurs : à relire (`selection`, `selectedText`).
    @discardableResult
    func select(_ range: Range<Int>) -> Bool {
        var wanted = CFRange(location: range.lowerBound, length: range.count)
        guard let value = AXValueCreate(.cfRange, &wanted) else { return false }
        return AXUIElementSetAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, value) == .success
    }

    /// Le texte sélectionné, ou nil si l'app ne le donne pas.
    func selectedText() -> String? {
        FocusedTextReader.stringAttribute(element, kAXSelectedTextAttribute)
    }

    /// Une zone de texte d'une page web : ses positions peuvent ne pas être celles de son texte. nil : l'app ne
    /// répond pas.
    func isWebContent() -> Bool? {
        var names: CFArray?
        guard AXUIElementCopyAttributeNames(element, &names) == .success, let names = names as? [String] else { return nil }
        return names.contains("AXDOMClassList")
    }

    /// La sélection actuelle, ou nil si l'app ne répond pas.
    func selection() -> Range<Int>? {
        FocusedTextReader.selectedRange(element).map { $0.location..<($0.location + $0.length) }
    }

    /// Avant de coller et avant chaque écriture de sélection : le focus a-t-il quitté ce champ, ou est-il passé dans un
    /// champ mot de passe ou sous saisie sécurisée ? (`ApplyCancelRule.cancelsWrite`). Un focus inconnu (l'app ne
    /// répond pas) compte comme parti : rien n'est écrit sans le savoir.
    func focusMovedAway() -> Bool {
        focus() != .onReadField
    }

    /// Où est le focus : sur ce champ, ailleurs, ou inconnu si l'app ne répond pas (`ApplyCancelRule.focus`).
    func focus() -> ApplyCancelRule.Focus {
        let focused = FocusedTextReader.focusedElement(pid: FocusedTextReader.processID(of: element))
        return ApplyCancelRule.focus(
            focusedIsReadField: focused.map { CFEqual($0, element) },
            subrole: focused.flatMap { FocusedTextReader.stringAttribute($0, kAXSubroleAttribute) },
            secureInput: IsSecureEventInputEnabled()
        )
    }

    /// La valeur entière du champ, ou nil si l'app ne répond pas.
    func value() -> String? {
        FocusedTextReader.stringAttribute(element, kAXValueAttribute)
    }
}
