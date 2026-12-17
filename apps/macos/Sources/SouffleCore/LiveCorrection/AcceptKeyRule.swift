/// Décide, dans le rappel du tap clavier, si un appui sur Tab accepte la suggestion (avalé) ou passe à l'app.
/// Entiers bruts seulement : le rappel C l'appelle sans AppKit ni allocation.
public enum AcceptKeyRule {
    public enum Decision: Equatable, Sendable {
        case swallow, pass
    }

    /// `kVK_Tab`.
    public static let tabKeyCode: Int64 = 0x30
    /// ⇧ ⌃ ⌥ ⌘ et fn (`kCGEventFlagMaskShift`, `Control`, `Alternate`, `Command`, `SecondaryFn`). Verr. Maj ne compte pas.
    static let modifierMask: UInt64 = 0x0002_0000 | 0x0004_0000 | 0x0008_0000 | 0x0010_0000 | 0x0080_0000

    /// Tab sans ⇧ ⌃ ⌥ ⌘ ni fn : la seule touche que le tap peut avaler, et que l'observateur passif ignore.
    public static func isPlainTab(keyCode: Int64, flags: UInt64) -> Bool {
        keyCode == tabKeyCode && flags & modifierMask == 0
    }

    /// Avale seulement un Tab sans modificateur, pas une répétition, pas posté par Souffle, pendant le bail.
    /// `nowNanos` et `armedUntilNanos` : même horloge (`CLOCK_UPTIME_RAW`).
    public static func decide(keyCode: Int64, flags: UInt64, isAutorepeat: Bool, sourceUserData: Int64,
                              nowNanos: UInt64, armedUntilNanos: UInt64) -> Decision {
        guard isPlainTab(keyCode: keyCode, flags: flags),
              !isAutorepeat,
              sourceUserData != SyntheticEvent.marker,
              nowNanos < armedUntilNanos else { return .pass }
        return .swallow
    }
}
