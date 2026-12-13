import Testing
@testable import SouffleCore

/// La carte « Prendre des notes ? » : quand elle vient, quand elle part, et quand un appel enregistré est fini.
/// Le temps est donné, jamais attendu.
@Suite("Call offer policy")
struct CallOfferPolicyTests {
    private let meet = CallDetection(platform: .meet, appBundleID: "com.google.chrome", via: .browserTab)
    private let zoom = CallDetection(platform: .zoom, appBundleID: "us.zoom.xos", via: .app)

    /// Lectures toutes les 2 s de `from` à `to` compris ; rend les actions non nulles.
    private func run(_ policy: inout CallOfferPolicy, _ detection: CallDetection?, microphone: Bool = true,
                     from: Double, to: Double) -> [CallOfferAction] {
        stride(from: from, through: to, by: 2).compactMap {
            policy.update(detection: detection, detectedAppUsesMicrophone: microphone, at: $0)
        }
    }

    @Test func offersAfterThreeSecondsOfTheSameCall() {
        var policy = CallOfferPolicy()
        #expect(policy.update(detection: meet, detectedAppUsesMicrophone: false, at: 100) == nil)
        #expect(policy.update(detection: meet, detectedAppUsesMicrophone: true, at: 102) == nil)
        #expect(policy.update(detection: meet, detectedAppUsesMicrophone: true, at: 104) == .offer(meet))
    }

    @Test func aMicrophoneOpenedBrieflyBringsNothing() {
        var policy = CallOfferPolicy()
        #expect(run(&policy, meet, from: 0, to: 2).isEmpty)
        #expect(run(&policy, nil, microphone: false, from: 4, to: 40).isEmpty)
        // Une autre détection recommence le compte.
        #expect(run(&policy, zoom, from: 42, to: 44).isEmpty)
        #expect(run(&policy, zoom, from: 46, to: 46) == [.offer(zoom)])
    }

    @Test func anIgnoredOfferIsWithdrawnAfterTenSecondsAndNotOfferedAgain() {
        var policy = CallOfferPolicy()
        #expect(run(&policy, meet, from: 0, to: 4) == [.offer(meet)])
        #expect(run(&policy, meet, from: 6, to: 14) == [.withdraw])
        #expect(run(&policy, meet, from: 16, to: 600).isEmpty)
    }

    @Test func aDeclinedCallIsNotOfferedAgainEvenAcrossTabSwitchesAndShortMutes() {
        var policy = CallOfferPolicy()
        #expect(run(&policy, meet, from: 0, to: 4) == [.offer(meet)])
        policy.decline()
        // Onglet changé : le titre ne dit plus Meet, Chrome garde le micro.
        #expect(run(&policy, nil, from: 6, to: 60).isEmpty)
        // Micro lâché 20 s, puis repris : même appel.
        #expect(run(&policy, nil, microphone: false, from: 62, to: 82).isEmpty)
        #expect(run(&policy, meet, from: 84, to: 200).isEmpty)
    }

    @Test func theNextCallIsOfferedOnceTheAppLeftTheMicrophoneForThirtySeconds() {
        var policy = CallOfferPolicy()
        #expect(run(&policy, meet, from: 0, to: 4) == [.offer(meet)])
        policy.decline()
        #expect(run(&policy, nil, microphone: false, from: 6, to: 36).isEmpty)
        #expect(policy.call == nil)
        #expect(run(&policy, meet, from: 38, to: 42) == [.offer(meet)])
    }

    @Test func anOfferIsWithdrawnWhenTheCallStopsBeforeAnAnswer() {
        var policy = CallOfferPolicy()
        #expect(run(&policy, meet, from: 0, to: 4) == [.offer(meet)])
        #expect(policy.update(detection: nil, detectedAppUsesMicrophone: false, at: 6) == .withdraw)
        #expect(policy.call == nil)
    }

    @Test func aRecordedCallEndsThirtySecondsAfterItsAppLeftTheMicrophone() {
        var policy = CallOfferPolicy()
        #expect(run(&policy, meet, from: 0, to: 4) == [.offer(meet)])
        policy.recordingStarted()
        #expect(policy.isRecording)
        // Pendant l'enregistrement, rien n'est lu par l'accessibilité : micro seulement, onglets indifférents.
        #expect(run(&policy, nil, from: 6, to: 900).isEmpty)
        // Un micro coupé 28 s ne finit rien.
        #expect(run(&policy, nil, microphone: false, from: 902, to: 930).isEmpty)
        #expect(run(&policy, nil, from: 932, to: 940).isEmpty)
        #expect(run(&policy, nil, microphone: false, from: 942, to: 970) == [])
        #expect(policy.update(detection: nil, detectedAppUsesMicrophone: false, at: 972) == .callEnded)
        #expect(!policy.isRecording)
    }

    @Test func aStoppedRecordingIsNotOfferedAgainForTheSameCall() {
        var policy = CallOfferPolicy()
        #expect(run(&policy, zoom, from: 0, to: 4) == [.offer(zoom)])
        policy.recordingStarted()
        policy.recordingStopped()
        #expect(run(&policy, zoom, from: 6, to: 300).isEmpty)
    }

    @Test func aRecordingStartedWithoutACallNeverEndsByItself() {
        var policy = CallOfferPolicy()
        policy.recordingStarted()
        #expect(!policy.isRecording)
        #expect(run(&policy, nil, microphone: false, from: 0, to: 120).isEmpty)
    }
}
