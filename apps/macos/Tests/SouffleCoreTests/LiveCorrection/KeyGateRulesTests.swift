import Testing
@testable import SouffleCore

@Suite("AcceptKeyRule")
struct AcceptKeyRuleTests {
    private func decide(keyCode: Int64 = AcceptKeyRule.tabKeyCode, flags: UInt64 = 0, repeat isAutorepeat: Bool = false,
                        source: Int64 = 0, now: UInt64 = 1_000, until: UInt64 = 2_000) -> AcceptKeyRule.Decision {
        AcceptKeyRule.decide(keyCode: keyCode, flags: flags, isAutorepeat: isAutorepeat, sourceUserData: source,
                             nowNanos: now, armedUntilNanos: until)
    }

    @Test("A plain Tab during the lease is swallowed")
    func plainTab() {
        #expect(decide() == .swallow)
    }

    @Test("Lease expired or never armed: Tab passes")
    func lease() {
        #expect(decide(now: 2_000, until: 2_000) == .pass)
        #expect(decide(now: 5, until: 0) == .pass)
    }

    @Test("Any other key passes")
    func otherKeys() {
        #expect(decide(keyCode: 0x00) == .pass) // a
        #expect(decide(keyCode: 0x24) == .pass) // Retour
    }

    @Test("Tab with ⇧, ⌃, ⌥, ⌘ or fn passes; Caps Lock does not matter")
    func modifiers() {
        for flag: UInt64 in [0x0002_0000, 0x0004_0000, 0x0008_0000, 0x0010_0000, 0x0080_0000] {
            #expect(decide(flags: flag) == .pass)
        }
        #expect(decide(flags: 0x0001_0000) == .swallow)
    }

    @Test("Autorepeat and Souffle's own keys pass; probe keys count as the user's")
    func sources() {
        #expect(decide(repeat: true) == .pass)
        #expect(decide(source: SyntheticEvent.marker) == .pass)
        #expect(decide(source: SyntheticEvent.probeMarker) == .swallow)
    }

    @Test("Plain Tab, the key the passive observer ignores: Tab alone or with Caps Lock only")
    func plainTabPredicate() {
        #expect(AcceptKeyRule.isPlainTab(keyCode: AcceptKeyRule.tabKeyCode, flags: 0))
        #expect(AcceptKeyRule.isPlainTab(keyCode: AcceptKeyRule.tabKeyCode, flags: 0x0001_0000))
        #expect(!AcceptKeyRule.isPlainTab(keyCode: AcceptKeyRule.tabKeyCode, flags: 0x0002_0000)) // ⇧Tab
        #expect(!AcceptKeyRule.isPlainTab(keyCode: AcceptKeyRule.tabKeyCode, flags: 0x0010_0000)) // ⌘Tab
        #expect(!AcceptKeyRule.isPlainTab(keyCode: 0x00, flags: 0))
    }
}

@Suite("TapHealth")
struct TapHealthTests {
    @Test("A timeout gives up at once, for good")
    func timeout() {
        var health = TapHealth()
        #expect(health.disabled(.timeout, at: 0) == .giveUp)
        #expect(health.hasGivenUp)
        #expect(health.disabled(.userInput, at: 600) == .giveUp)
    }

    @Test("User-input disables are repaired, up to a limit per window")
    func userInput() {
        var health = TapHealth(maxUserInputDisables: 3, window: 60)
        #expect(health.disabled(.userInput, at: 0) == .reenableIfArmed)
        #expect(health.disabled(.userInput, at: 10) == .reenableIfArmed)
        #expect(health.disabled(.userInput, at: 20) == .giveUp)
    }

    @Test("Old user-input disables fall out of the window")
    func window() {
        var health = TapHealth(maxUserInputDisables: 3, window: 60)
        _ = health.disabled(.userInput, at: 0)
        _ = health.disabled(.userInput, at: 10)
        #expect(health.disabled(.userInput, at: 75) == .reenableIfArmed)
        #expect(!health.hasGivenUp)
    }
}

@Suite("ModifierTap")
struct ModifierTapTests {
    @Test("Right ⌥ pressed and released alone, quickly: gesture")
    func quickTap() {
        var tap = ModifierTap()
        let gesture1 = tap.modifier(keyCode: ModifierTap.rightOption, isDown: true, at: 1.0)
        #expect(!gesture1)
        let gesture2 = tap.modifier(keyCode: ModifierTap.rightOption, isDown: false, at: 1.2)
        #expect(gesture2)
    }

    @Test("Held too long: no gesture")
    func held() {
        var tap = ModifierTap()
        _ = tap.modifier(keyCode: ModifierTap.rightOption, isDown: true, at: 1.0)
        let gesture3 = tap.modifier(keyCode: ModifierTap.rightOption, isDown: false, at: 1.5)
        #expect(!gesture3)
    }

    @Test("⌥ + a letter (AZERTY characters) or ⌥ + ⇧: never a gesture")
    func chords() {
        var tap = ModifierTap()
        _ = tap.modifier(keyCode: ModifierTap.rightOption, isDown: true, at: 1.0)
        tap.otherKey()
        let gesture4 = tap.modifier(keyCode: ModifierTap.rightOption, isDown: false, at: 1.1)
        #expect(!gesture4)
        _ = tap.modifier(keyCode: ModifierTap.rightOption, isDown: true, at: 2.0)
        _ = tap.modifier(keyCode: 0x38, isDown: true, at: 2.05) // ⇧ gauche
        let gesture5 = tap.modifier(keyCode: ModifierTap.rightOption, isDown: false, at: 2.1)
        #expect(!gesture5)
    }

    @Test("Left ⌥ is not the gesture; a release without press is ignored")
    func otherSide() {
        var tap = ModifierTap()
        _ = tap.modifier(keyCode: 0x3A, isDown: true, at: 1.0) // ⌥ gauche
        let gesture6 = tap.modifier(keyCode: 0x3A, isDown: false, at: 1.1)
        #expect(!gesture6)
        let gesture7 = tap.modifier(keyCode: ModifierTap.rightOption, isDown: false, at: 1.2)
        #expect(!gesture7)
    }
}
