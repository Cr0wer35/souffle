import SouffleCore
import Testing

@Suite("MacDictationShortcut")
struct MacDictationShortcutTests {
    private func shortcut(enabled: Int = 1, type: String, _ parameters: [Int]) -> MacDictationShortcut {
        MacDictationShortcut(entry: ["enabled": enabled, "value": ["type": type, "parameters": parameters] as [String: Any]])
    }

    @Test("Never changed, or unreadable: fn pressed twice, as on a new Mac")
    func unknown() {
        for entry in [nil, [:], ["enabled": 1], ["enabled": 1, "value": "?"]] as [[String: Any]?] {
            #expect(MacDictationShortcut(entry: entry).starts(with: .fn))
            #expect(!MacDictationShortcut(entry: entry).starts(with: .rightOption))
        }
    }

    /// Le Mac de Mathis, 17/12 : la Dictée est activée, son raccourci est éteint, et l'avertissement s'affichait.
    @Test("Turned off: nothing to warn about")
    func off() {
        let off = shortcut(enabled: 0, type: "standard", [65535, 65535, 0])
        #expect(DictationKey.allCases.allSatisfy { !off.starts(with: $0) })
    }

    @Test("Another key: only that one is in the way")
    func anotherKey() {
        let control = shortcut(type: "modifier", [0x4_0000, 0])
        #expect(DictationKey.allCases.allSatisfy { !control.starts(with: $0) })
        let command = shortcut(type: "modifier", [0x10_0000, 0])
        #expect(command.starts(with: .rightCommand) && !command.starts(with: .fn))
        #expect(!shortcut(type: "standard", [100, 2, 0x10_0000]).starts(with: .rightCommand))
    }
}
