#if LIVE_CORRECTION_PROBE
import ApplicationServices

/// Un élément d'accessibilité, pour `WebFieldMeasure` : ce que la lecture de tous les jours ne demande pas encore.
/// Chaque appel est borné par le délai de messagerie.
struct AXNode {
    static let selectedMarkers = "AXSelectedTextMarkerRange"
    private static let messagingTimeout: Float = 0.5

    private let element: AXUIElement

    private init(_ element: AXUIElement) {
        self.element = element
        AXUIElementSetMessagingTimeout(element, Self.messagingTimeout)
    }

    static func focused(in pid: pid_t) -> AXNode? {
        AXNode(AXUIElementCreateApplication(pid)).node(kAXFocusedUIElementAttribute)
    }

    var role: String? { copy(kAXRoleAttribute) as? String }
    var subrole: String? { copy(kAXSubroleAttribute) as? String }
    var value: String? { copy(kAXValueAttribute) as? String }
    var selectedText: String? { copy(kAXSelectedTextAttribute) as? String }

    var pid: pid_t? {
        var pid: pid_t = 0
        return AXUIElementGetPid(element, &pid) == .success ? pid : nil
    }

    var attributeNames: [String] {
        var names: CFArray?
        guard AXUIElementCopyAttributeNames(element, &names) == .success else { return [] }
        return names as? [String] ?? []
    }

    var selectedRange: Range<Int>? {
        var range = CFRange()
        guard let value = Self.axValue(copy(kAXSelectedTextRangeAttribute)), AXValueGetValue(value, .cfRange, &range),
              range.location >= 0, range.length >= 0 else { return nil }
        return range.location..<(range.location + range.length)
    }

    var frame: CGRect? {
        var rect = CGRect.zero
        guard let value = Self.axValue(copy("AXFrame")), AXValueGetValue(value, .cgRect, &rect) else { return nil }
        return rect
    }

    /// Les morceaux de texte sous cet élément, dans l'ordre de lecture.
    func texts(maxVisited: Int) -> [AXNode] {
        var found: [AXNode] = []
        var waiting = [self]
        var visited = 0
        while let node = waiting.popLast(), visited < maxVisited {
            visited += 1
            if node.role == kAXStaticTextRole { found.append(node) } else { waiting.append(contentsOf: node.children.reversed()) }
        }
        return found
    }

    func bounds(_ range: Range<Int>) -> CGRect? {
        var range = CFRange(location: range.lowerBound, length: range.count)
        var rect = CGRect.zero
        guard let parameter = AXValueCreate(.cfRange, &range),
              let value = Self.axValue(copy(kAXBoundsForRangeParameterizedAttribute, parameter)),
              AXValueGetValue(value, .cgRect, &rect) else { return nil }
        return rect
    }

    /// La plage de texte d'un autre élément, dans les repères des pages web.
    func markers(around other: AXNode) -> CFTypeRef? {
        copy("AXTextMarkerRangeForUIElement", other.element)
    }

    func canSet(_ attribute: String) -> Bool {
        var settable = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(element, attribute as CFString, &settable) == .success && settable.boolValue
    }

    @discardableResult
    func select(_ range: Range<Int>) -> Bool {
        var range = CFRange(location: range.lowerBound, length: range.count)
        guard let value = AXValueCreate(.cfRange, &range) else { return false }
        return set(kAXSelectedTextRangeAttribute, value)
    }

    func set(_ attribute: String, _ value: CFTypeRef) -> Bool {
        AXUIElementSetAttributeValue(element, attribute as CFString, value) == .success
    }

    func copy(_ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success ? value : nil
    }

    private func copy(_ attribute: String, _ parameter: CFTypeRef) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyParameterizedAttributeValue(element, attribute as CFString, parameter, &value) == .success ? value : nil
    }

    private func node(_ attribute: String) -> AXNode? {
        guard let value = copy(attribute), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return AXNode(value as! AXUIElement)
    }

    private var children: [AXNode] { (copy(kAXChildrenAttribute) as? [AXUIElement] ?? []).map(AXNode.init) }

    private static func axValue(_ value: CFTypeRef?) -> AXValue? {
        guard let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        return (value as! AXValue)
    }
}
#endif
