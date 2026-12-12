import Testing
import SouffleCore

@Suite("SyntheticEvent")
struct SyntheticEventTests {
    @Test("The marker keeps the value already stamped on Souffle's paste")
    func markerValue() {
        #expect(SyntheticEvent.marker == 0x534F_5546)
    }

    @Test("Probe keys are told apart from Souffle's own keys")
    func probeDiffers() {
        #expect(SyntheticEvent.probeMarker != SyntheticEvent.marker)
        #expect(SyntheticEvent.probeMarker != 0)
    }
}
