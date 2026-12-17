import Testing
@testable import SouffleCore

@Suite("OutputMuteRule")
struct OutputMuteRuleTests {
    @Test("Muted where the device can be, volume at 0 otherwise, nothing where neither exists")
    func cut() {
        #expect(OutputMuteRule.cut(OutputControls(isMuted: false, volume: 0.6)) == .mute)
        #expect(OutputMuteRule.cut(OutputControls(isMuted: false, volume: nil)) == .mute)
        #expect(OutputMuteRule.cut(OutputControls(isMuted: nil, volume: 0.6)) == .volume(was: 0.6))
        #expect(OutputMuteRule.cut(OutputControls(isMuted: nil, volume: nil)) == nil)
    }

    @Test("Already silent: nothing is cut, so nothing is turned back on after")
    func alreadySilent() {
        #expect(OutputMuteRule.cut(OutputControls(isMuted: true, volume: 0.6)) == nil)
        #expect(OutputMuteRule.cut(OutputControls(isMuted: false, volume: 0)) == nil)
        #expect(OutputMuteRule.cut(OutputControls(isMuted: nil, volume: 0)) == nil)
    }

    @Test("Given back only if still as Souffle left it; no answer is never taken for the user's own change")
    func giveBack() {
        #expect(OutputMuteRule.giveBack(.mute, now: OutputControls(isMuted: true, volume: 0.6)) == .giveBack)
        #expect(OutputMuteRule.giveBack(.mute, now: OutputControls(isMuted: false, volume: 0.3)) == .leave)
        #expect(OutputMuteRule.giveBack(.mute, now: OutputControls(isMuted: nil, volume: 0.3)) == .unreadable)
        #expect(OutputMuteRule.giveBack(.volume(was: 0.6), now: OutputControls(isMuted: nil, volume: 0)) == .giveBack)
        #expect(OutputMuteRule.giveBack(.volume(was: 0.6), now: OutputControls(isMuted: nil, volume: 0.2)) == .leave)
        #expect(OutputMuteRule.giveBack(.volume(was: 0.6), now: OutputControls(isMuted: nil, volume: nil)) == .unreadable)
        // Un appareil arrondit le 0 demandé : le son doit revenir quand même.
        #expect(OutputMuteRule.giveBack(.volume(was: 0.6), now: OutputControls(isMuted: nil, volume: 0.004)) == .giveBack)
    }
}
