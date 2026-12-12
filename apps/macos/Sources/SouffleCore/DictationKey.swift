/// La touche que l'on maintient pour dicter. Souffle n'intercepte rien : seules des touches qui ne tapent
/// rien quand on les tient seules sont proposées. ⌃ droite n'en fait pas partie : ⌃ est le modificateur
/// du mode commande.
///
/// Le décodage lit `NSEvent.modifierFlags.rawValue` d'un événement flagsChanged. Les touches de droite
/// se distinguent de leur jumelle de gauche par les bits dépendants du périphérique (IOLLEvent.h).
public enum DictationKey: String, CaseIterable, Sendable {
    case fn
    case rightOption
    case rightCommand

    /// Lit une préférence enregistrée ; une valeur inconnue revient à fn.
    public init(storedValue: String?) {
        self = storedValue.flatMap(DictationKey.init(rawValue:)) ?? .fn
    }

    /// Nom de la touche dans l'interface, avec une espace insécable pour ne jamais être coupé.
    public var label: String {
        switch self {
        case .fn: "fn"
        case .rightOption: "⌥\u{00A0}droite"
        case .rightCommand: "⌘\u{00A0}droite"
        }
    }

    /// Code de la touche physique (Events.h : kVK_Function, kVK_RightOption, kVK_RightCommand).
    public var keyCode: UInt16 {
        switch self {
        case .fn: 0x3F
        case .rightOption: 0x3D
        case .rightCommand: 0x36
        }
    }

    /// La touche est enfoncée, d'après les drapeaux d'un événement flagsChanged.
    /// Pour une touche de droite, le bit de son côté est exigé : la jumelle de gauche ne déclenche rien.
    public func isDown(modifierRawValue: UInt) -> Bool {
        modifierRawValue & sharedFlag != 0 && modifierRawValue & sideFlag == sideFlag
    }

    /// La touche est peut-être encore enfoncée, d'après l'état du clavier relevé hors événement.
    /// Seul le drapeau commun aux deux côtés est lu : rien ne garantit que ce relevé porte les bits
    /// dépendants du périphérique. Faux veut dire relâchée à coup sûr.
    public func mayBeDown(modifierRawValue: UInt) -> Bool {
        modifierRawValue & sharedFlag != 0
    }

    /// ⌃ est enfoncé (à gauche ou à droite) : la dictée est une commande.
    public static func isControlDown(modifierRawValue: UInt) -> Bool {
        modifierRawValue & Flag.control != 0
    }

    /// Drapeau indépendant du périphérique, commun aux deux côtés.
    private var sharedFlag: UInt {
        switch self {
        case .fn: Flag.secondaryFn
        case .rightOption: Flag.alternate
        case .rightCommand: Flag.command
        }
    }

    /// Bit dépendant du périphérique propre à la touche de droite ; aucun pour fn, qui n'a pas de jumelle.
    private var sideFlag: UInt {
        switch self {
        case .fn: 0
        case .rightOption: Flag.deviceRightAlternate
        case .rightCommand: Flag.deviceRightCommand
        }
    }

    /// Masques de IOKit/hidsystem/IOLLEvent.h.
    private enum Flag {
        static let control: UInt = 0x0004_0000 // NX_CONTROLMASK
        static let alternate: UInt = 0x0008_0000 // NX_ALTERNATEMASK
        static let command: UInt = 0x0010_0000 // NX_COMMANDMASK
        static let secondaryFn: UInt = 0x0080_0000 // NX_SECONDARYFNMASK
        static let deviceRightCommand: UInt = 0x10 // NX_DEVICERCMDKEYMASK
        static let deviceRightAlternate: UInt = 0x40 // NX_DEVICERALTKEYMASK
    }
}
