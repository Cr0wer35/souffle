import Testing
@testable import SouffleCore

@Suite("SilentCaptureDetector")
struct SilentCaptureDetectorTests {
    /// Un morceau toutes les 0,5 s de `from` à `to` inclus ; rend les instants où le détecteur a signalé.
    private func feed(_ detector: inout SilentCaptureDetector, from: Double, to: Double,
                      silent: Bool = true, othersPlaying: Bool = true) -> [Double] {
        stride(from: from, through: to, by: 0.5).filter { time in
            detector.observe(chunkIsSilent: silent, othersPlaying: othersPlaying, at: time)
        }
    }

    @Test func zerosWhileAnotherAppPlaysAreReportedAfterFiveSeconds() {
        var detector = SilentCaptureDetector()
        #expect(feed(&detector, from: 100, to: 104.5).isEmpty)
        #expect(feed(&detector, from: 105, to: 105) == [105])
    }

    @Test func zerosWithNothingPlayingAreARealSilence() {
        var detector = SilentCaptureDetector()
        #expect(feed(&detector, from: 0, to: 60, othersPlaying: false).isEmpty)
    }

    /// Du son capté prouve la permission : les zéros d'ensuite sont ceux d'un appel où personne ne parle.
    @Test func soundOnceCapturedSettlesThePermission() {
        var detector = SilentCaptureDetector()
        #expect(feed(&detector, from: 0, to: 4.5).isEmpty)
        #expect(feed(&detector, from: 5, to: 5, silent: false).isEmpty)
        #expect(feed(&detector, from: 5.5, to: 60).isEmpty)
    }

    @Test func playbackStoppingResetsTheCount() {
        var detector = SilentCaptureDetector()
        #expect(feed(&detector, from: 0, to: 4.5).isEmpty)
        #expect(feed(&detector, from: 5, to: 8, othersPlaying: false).isEmpty)
        #expect(feed(&detector, from: 8.5, to: 13).isEmpty)
        #expect(feed(&detector, from: 13.5, to: 13.5) == [13.5])
    }

    @Test func reportsOnlyOnce() {
        var detector = SilentCaptureDetector()
        #expect(feed(&detector, from: 0, to: 60) == [5])
    }
}
