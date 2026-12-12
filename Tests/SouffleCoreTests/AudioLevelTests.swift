import Testing
@testable import SouffleCore

@Suite("AudioLevel and LevelEnvelope")
struct AudioLevelTests {
    @Test func perceptualScaleIsClamped() {
        #expect(AudioLevel.perceptual(rms: 0) == 0)
        #expect(AudioLevel.perceptual(rms: 1) == 1)
        let speech = AudioLevel.perceptual(rms: 0.05) // ≈ -26 dBFS
        #expect(speech > 0.5 && speech < 0.8)
    }

    @Test func envelopeRisesFastAndFallsSlowly() {
        var envelope = LevelEnvelope(attack: 0.05, release: 0.2)
        envelope.update(1, at: 0)
        #expect(envelope.value(at: 0.05) == 1) // montée complète après l'attaque
        envelope.update(0, at: 1)
        #expect(envelope.value(at: 1.05) > 0.3) // encore haut peu après : descente lente
        #expect(envelope.value(at: 1.2) == 0)
    }

    @Test func envelopeContinuesFromTheDisplayedValue() {
        var envelope = LevelEnvelope(attack: 0.05, release: 0.2)
        envelope.update(1, at: 0)
        let midway = envelope.value(at: 0.02)
        envelope.update(0, at: 0.02)
        #expect(envelope.value(at: 0.02) == midway) // pas de saut quand une nouvelle mesure arrive
    }
}
