import AppKit
import SouffleCore

/// Observe la frappe pour la correction en direct, sans jamais l'intercepter.
///
/// Moniteurs NSEvent passifs (global + local), comme `FnKeyMonitor` : macOS leur remet une copie des événements,
/// de façon asynchrone ; un Souffle lent ne retarde aucune touche. Seul le tap d'acceptation (`AcceptKeyTap`) peut
/// avaler une touche, et seulement Tab : ici, chaque Tab seul est transmis avec son instant et s'il pouvait être
/// avalé ; la machine écarte celui que le tap a avalé (`ApplyCancelRule`) et traite les autres comme toute touche.
///
/// Ce qui est tapé dans Souffle n'est jamais une frappe à corriger : la discussion d'une réunion prend le clavier en laissant
/// une autre app au premier plan, et la pause qui suit ferait lire le champ de cette app.
@MainActor
final class LiveCorrectionKeyObserver {
    /// `kVK_Escape`.
    private static let escapeKeyCode: UInt16 = 0x35

    private let onKeystroke: (Double, TypingKeyRule.Kind) -> Void
    /// Un Tab seul : son instant, et si c'est une répétition (que le tap n'avale jamais).
    private let onPlainTab: (Double, Bool) -> Void
    private let onAcceptGesture: (Double) -> Void
    private let onDismiss: (Double) -> Void
    private let onUndo: (Double) -> Void
    private let onFocusMoved: (Double) -> Void
    /// Le geste de correction, relu à chaque événement : il suit les réglages sans relance.
    private let gesture: () -> CorrectionGesture
    private var modifierTap = ModifierTap()
    /// La touche que suit `modifierTap`.
    private var tapKeyCode = ModifierTap.rightOption
    private var monitors: [Any] = []
    private var ownWindowObserver: (any NSObjectProtocol)?

    /// Le tap était-il armé à cet instant (secondes depuis le démarrage) ? Sert seulement à compter les Tab vus.
    var wasArmed: (Double) -> Bool = { _ in false }
    /// Tab seuls reçus par les moniteurs pendant que le tap était armé : dit si macOS remet aux moniteurs
    /// une touche avalée par un tap (troisième hypothèse du plan).
    private(set) var tabsSeenWhileArmed = 0

    /// Chaque instant est `NSEvent.timestamp` : secondes depuis le démarrage, l'horloge de la machine à états.
    init(gesture: @escaping () -> CorrectionGesture,
         onKeystroke: @escaping (Double, TypingKeyRule.Kind) -> Void, onPlainTab: @escaping (Double, Bool) -> Void,
         onAcceptGesture: @escaping (Double) -> Void,
         onDismiss: @escaping (Double) -> Void, onUndo: @escaping (Double) -> Void,
         onFocusMoved: @escaping (Double) -> Void) {
        self.gesture = gesture
        self.onKeystroke = onKeystroke
        self.onPlainTab = onPlainTab
        self.onAcceptGesture = onAcceptGesture
        self.onDismiss = onDismiss
        self.onUndo = onUndo
        self.onFocusMoved = onFocusMoved
    }

    func start() {
        guard monitors.isEmpty else { return }
        let mask: NSEvent.EventTypeMask = [.keyDown, .flagsChanged, .leftMouseDown]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask.union(.rightMouseDown), handler: { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
        }) {
            monitors.append(global)
        }
        // Le moniteur global ne voit pas les événements destinés à Souffle lui-même. Sans le clic droit, ni ctrl +
        // clic qui le remplace : sur la carte d'un mot, il ouvre « Ne plus corriger ».
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
            let opensMenu = event.type == .leftMouseDown && event.modifierFlags.contains(.control)
            if !opensMenu { MainActor.assumeIsolated { self?.leaveField(at: event.timestamp) } }
            return event
        }) {
            monitors.append(local)
        }
        // La carte d'une suggestion n'est jamais fenêtre clé (`NonKeyPanel`) : seules les fenêtres de Souffle et la discussion d'une réunion passent ici.
        ownWindowObserver = NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.leaveField(at: ProcessInfo.processInfo.systemUptime) }
        }
    }

    func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
        ownWindowObserver.map(NotificationCenter.default.removeObserver)
        ownWindowObserver = nil
        modifierTap = ModifierTap(keyCode: tapKeyCode)
    }

    /// Le clavier ou la souris est à Souffle : la suggestion en cours s'efface, aucune lecture ne commence.
    private func leaveField(at time: Double) {
        modifierTap.otherKey()
        onFocusMoved(time)
    }

    private func handle(_ event: NSEvent) {
        switch event.type {
        case .keyDown:
            handleKeyDown(event)
        case .flagsChanged:
            // Une combinaison est déclarée à macOS : rien à chercher ici.
            let gesture = gesture()
            guard let keyCode = gesture.keyCode else { return }
            if keyCode != tapKeyCode {
                tapKeyCode = keyCode
                modifierTap = ModifierTap(keyCode: tapKeyCode)
            }
            // Pour un autre modificateur, l'état importe peu : pressé ou relâché, il annule le geste.
            let isDown = gesture.isDown(modifierRawValue: event.modifierFlags.rawValue)
            if modifierTap.modifier(keyCode: event.keyCode, isDown: isDown, at: event.timestamp) {
                onAcceptGesture(event.timestamp)
            }
        case .leftMouseDown, .rightMouseDown:
            modifierTap.otherKey()
            onFocusMoved(event.timestamp)
        default:
            break
        }
    }

    private func handleKeyDown(_ event: NSEvent) {
        // Un Cmd+V ou un Tab rejoué par Souffle n'est pas une frappe de l'utilisateur.
        if event.cgEvent?.getIntegerValueField(.eventSourceUserData) == SyntheticEvent.marker { return }
        modifierTap.otherKey()
        // La combinaison qui corrige n'est pas une frappe : prise pour une, elle écarterait la correction qu'elle accepte.
        if gesture().combination?.matches(keyCode: event.keyCode, flags: event.modifierFlags.rawValue) == true { return }
        if AcceptKeyRule.isPlainTab(keyCode: Int64(event.keyCode), flags: UInt64(event.modifierFlags.rawValue)) {
            // Les répétitions passent toujours (le tap ne les avale pas) : les compter fausserait la mesure
            // « macOS remet-il aux moniteurs les Tab avalés ? ».
            if !event.isARepeat, wasArmed(event.timestamp) { tabsSeenWhileArmed += 1 }
            onPlainTab(event.timestamp, event.isARepeat)
            return
        }
        if event.keyCode == Self.escapeKeyCode {
            onDismiss(event.timestamp)
        } else if UndoKeyRule.isUndo(characters: event.charactersIgnoringModifiers,
                                     flags: UInt64(event.modifierFlags.rawValue)) {
            onUndo(event.timestamp)
        } else {
            onKeystroke(event.timestamp, TypingKeyRule.kind(characters: event.charactersIgnoringModifiers,
                                                            flags: UInt64(event.modifierFlags.rawValue)))
        }
    }
}
