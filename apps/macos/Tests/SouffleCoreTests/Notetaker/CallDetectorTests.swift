import Testing
@testable import SouffleCore

@Suite("CallDetector")
struct CallDetectorTests {
    private func mic(_ bundleID: String, titles: [String] = [], url: String? = nil) -> CallSignal {
        CallSignal(bundleID: bundleID, usesMicrophone: true, windowTitles: titles, url: url)
    }

    @Test func nativeAppsCountWhenTheyUseTheMicrophone() {
        #expect(CallDetector.detect([mic("us.zoom.xos")]) == CallDetection(platform: .zoom, appBundleID: "us.zoom.xos", via: .app))
        #expect(CallDetector.detect([mic("com.tinyspeck.slackmacgap")])?.platform == .slackHuddle)
        #expect(CallDetector.detect([mic("com.microsoft.teams")])?.platform == .teams)
    }

    @Test func nativeAppWithoutMicrophoneIsNotACall() {
        #expect(CallDetector.detect([CallSignal(bundleID: "us.zoom.xos", usesMicrophone: false)]) == nil)
    }

    @Test func helperProcessesMapToTheirApp() {
        let teams = CallDetector.detect([mic("com.microsoft.teams2.modulehost")])
        #expect(teams == CallDetection(platform: .teams, appBundleID: "com.microsoft.teams2", via: .app))
        #expect(CallDetector.parentBundleID("com.google.Chrome.helper") == "com.google.chrome")
        #expect(CallDetector.parentBundleID("us.zoom.xos") == "us.zoom.xos")
    }

    @Test func browserTabsNeedATitleOrUrlOfAKnownService() {
        let meet = CallDetector.detect([mic("com.google.Chrome.helper", titles: ["Meet - abc-defg-hij - Google Chrome"])])
        #expect(meet == CallDetection(platform: .meet, appBundleID: "com.google.chrome", via: .browserTab))
        #expect(CallDetector.detect([mic("com.apple.Safari", url: "https://teams.microsoft.com/v2/")])?.platform == .teams)
        #expect(CallDetector.detect([mic("company.thebrowser.Browser", url: "https://app.slack.com/huddle/T01/C02")])?.platform == .slackHuddle)
        #expect(CallDetector.detect([mic("org.mozilla.firefox", url: "https://app.zoom.us/wc/123/join")])?.platform == .zoom)
        #expect(CallDetector.detect([mic("com.google.Chrome", url: "https://meet.google.com/abc-defg-hij?authuser=0")])?.platform == .meet)
    }

    @Test func browserWithMicrophoneOnAnUnknownSiteIsNotACall() {
        #expect(CallDetector.detect([mic("com.google.Chrome", titles: ["Mémo vocal - YouTube"])]) == nil)
        #expect(CallDetector.detect([mic("com.google.Chrome", url: "https://meet.google.com/landing")]) == nil)
        #expect(CallDetector.detect([mic("com.google.Chrome")]) == nil)
    }

    @Test func browserTabWithoutMicrophoneIsNotACall() {
        let signal = CallSignal(bundleID: "com.google.Chrome", usesMicrophone: false, url: "https://meet.google.com/abc-defg-hij")
        #expect(CallDetector.detect([signal]) == nil)
    }

    @Test func unknownAppIsNotACall() {
        #expect(CallDetector.detect([mic("com.apple.VoiceMemos", titles: ["Meet - abc-defg-hij"])]) == nil)
    }

    @Test func nativeAppWinsOverABrowserTab() {
        let signals = [mic("com.google.Chrome", url: "https://meet.google.com/abc-defg-hij"), mic("us.zoom.xos")]
        #expect(CallDetector.detect(signals)?.platform == .zoom)
    }

    @Test func meetTitleWithEnDash() {
        #expect(CallDetector.platform(in: "Meet – xyz-abcd-efg") == .meet)
    }

    @Test func meetTitleWithTheNameOfTheMeeting() {
        #expect(CallDetector.platform(in: "Meet - Point hebdo - Google Chrome") == .meet)
        #expect(CallDetector.platform(in: "Meet – Réunion d’équipe") == .meet)
        #expect(CallDetector.platform(in: "Google Meet") == nil)
        #expect(CallDetector.platform(in: "Google Meet - Wikipédia") == nil)
        #expect(CallDetector.platform(in: "Meetup - Paris") == nil)
        #expect(CallDetector.platform(in: "Meet-up du jeudi | Eventbrite") == nil)
        #expect(CallDetector.platform(in: "meet-cute — Wikipedia") == nil)
    }

    @Test func callCapableAppsAreCallAppsBrowsersAndTheirHelpers() {
        #expect(CallDetector.isCallCapable("us.zoom.xos"))
        #expect(CallDetector.isCallCapable("com.microsoft.teams2.modulehost"))
        #expect(CallDetector.isCallCapable("com.google.Chrome.helper"))
        #expect(CallDetector.isCallCapable("company.thebrowser.Browser"))
        #expect(!CallDetector.isCallCapable("com.apple.Music"))
        #expect(!CallDetector.isCallCapable("com.apple.WebKit.GPU"))
    }
}
