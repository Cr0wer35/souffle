import ApplicationServices

/// Un élément d'accessibilité d'une autre app. Chaque appel est borné par le délai de messagerie : à faire hors du thread
/// principal. `@unchecked Sendable` : un élément s'utilise depuis n'importe quel thread.
struct AXNode: @unchecked Sendable {
    static let selectedMarkers = "AXSelectedTextMarkerRange"
    private static let messagingTimeout: Float = 0.25

    private let element: AXUIElement

    private init(_ element: AXUIElement) {
        self.element = element
        AXUIElementSetMessagingTimeout(element, Self.messagingTimeout)
    }

    static func focused(in pid: pid_t) -> AXNode? {
        application(pid).node(kAXFocusedUIElementAttribute)
    }

    /// L'élément qui a le focus ; l'app `pid` quand le système ne répond pas.
    static func focused(orIn pid: pid_t?) -> AXNode? {
        AXNode(AXUIElementCreateSystemWide()).node(kAXFocusedUIElementAttribute) ?? pid.flatMap(focused(in:))
    }

    static func application(_ pid: pid_t) -> AXNode { AXNode(AXUIElementCreateApplication(pid)) }

    /// Identité du champ, d'une lecture à l'autre.
    var id: Int { Int(bitPattern: CFHash(element)) }

    func isSame(as other: AXNode) -> Bool { CFEqual(element, other.element) }

    var role: String? { copy(kAXRoleAttribute) as? String }
    var subrole: String? { copy(kAXSubroleAttribute) as? String }
    var value: String? { copy(kAXValueAttribute) as? String }
    var selectedText: String? { copy(kAXSelectedTextAttribute) as? String }

    var pid: pid_t? {
        var pid: pid_t = 0
        return AXUIElementGetPid(element, &pid) == .success ? pid : nil
    }

    /// nil : l'app ne répond pas.
    var attributeNames: [String]? {
        var names: CFArray?
        guard AXUIElementCopyAttributeNames(element, &names) == .success else { return nil }
        return names as? [String]
    }

    var selectedRange: Range<Int>? { Self.range(copy(kAXSelectedTextRangeAttribute)) }

    var frame: CGRect? {
        var rect = CGRect.zero
        guard let value = Self.axValue(copy("AXFrame")), AXValueGetValue(value, .cgRect, &rect) else { return nil }
        return rect
    }

    /// Un morceau de texte d'une page, tel que lu.
    struct Piece: Sendable {
        let node: AXNode
        let text: String
        let selection: Range<Int>?
    }

    /// Les morceaux de texte sous cet élément, dans l'ordre de lecture, puces et numéros de liste compris. Le texte n'est
    /// demandé qu'à eux : jamais à un champ mot de passe de la page. nil : l'app ne répond pas, ou il y a plus de `maxVisited`
    /// éléments ; une lecture partielle tromperait.
    func pieces(maxVisited: Int) -> [Piece]? {
        var found: [Piece] = []
        var waiting = [self]
        var visited = 0
        while let node = waiting.popLast() {
            visited += 1
            guard visited <= maxVisited else { return nil }
            guard let values = node.copy([kAXRoleAttribute, kAXChildrenAttribute]) else { return nil }
            let role = values[0] as? String
            if role == kAXStaticTextRole || role == "AXListMarker" {
                guard let values = node.copy([kAXValueAttribute, kAXSelectedTextRangeAttribute]) else { return nil }
                guard let text = values[0] as? String, !text.isEmpty else { continue }
                found.append(Piece(node: node, text: text, selection: Self.range(values[1])))
            } else {
                waiting.append(contentsOf: (values[1] as? [AXUIElement] ?? []).reversed().map(AXNode.init))
            }
        }
        return found
    }

    /// Le texte de cette plage, d'après les positions de l'élément.
    func string(_ range: Range<Int>) -> String? {
        var range = CFRange(location: range.lowerBound, length: range.count)
        return AXValueCreate(.cfRange, &range).flatMap { copy(kAXStringForRangeParameterizedAttribute, $0) } as? String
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

    /// Plusieurs attributs d'un coup, dans l'ordre ; nil pour celui que l'élément n'a pas. nil pour le tout : pas de réponse.
    private func copy(_ attributes: [String]) -> [CFTypeRef?]? {
        var values: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(element, attributes as CFArray, [], &values) == .success,
              let values = values as [AnyObject]?, values.count == attributes.count else { return nil }
        return values.map { value in Self.axValue(value).map(AXValueGetType) == .axError ? nil : value }
    }

    private func copy(_ attribute: String, _ parameter: CFTypeRef) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyParameterizedAttributeValue(element, attribute as CFString, parameter, &value) == .success ? value : nil
    }

    private func node(_ attribute: String) -> AXNode? {
        guard let value = copy(attribute), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return AXNode(value as! AXUIElement)
    }

    private static func range(_ value: CFTypeRef?) -> Range<Int>? {
        var range = CFRange()
        guard let value = axValue(value), AXValueGetValue(value, .cfRange, &range), range.location >= 0, range.length >= 0 else { return nil }
        return range.location..<(range.location + range.length)
    }

    private static func axValue(_ value: CFTypeRef?) -> AXValue? {
        guard let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        return (value as! AXValue)
    }
}
