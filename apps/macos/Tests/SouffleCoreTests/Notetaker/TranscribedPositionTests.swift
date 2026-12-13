import Testing
import SouffleCore

@Suite("TranscribedPosition")
struct TranscribedPositionTests {
    @Test("Audio the server never confirmed is lost, even if it was sent")
    func unconfirmed() {
        var position = TranscribedPosition(startMs: 10_000)
        #expect(position.lostAtMs == 10_000)
        position.confirm(untilMs: 15_000)
        #expect(position.lostAtMs == 13_000) // les deux dernières secondes : un mot a pu être dit sans qu'on le sache
        position.confirm(untilMs: 12_000)
        #expect(position.lostAtMs == 13_000)
    }

    @Test("A sentence being said is lost from its start, until it is committed")
    func pendingSentence() {
        var position = TranscribedPosition(startMs: 0)
        position.confirm(untilMs: 60_000)
        position.apply(.partial(text: ""))
        #expect(position.lostAtMs == 58_000)
        position.apply(.partial(text: "Bon"))
        position.confirm(untilMs: 65_000)
        position.apply(.partial(text: "Bonjour à tous"))
        #expect(position.lostAtMs == 58_000)
        position.apply(.committedWithTimestamps(text: "Bonjour à tous.", words: [
            ScribeWord(text: "Bonjour", startSeconds: 58.5, endSeconds: 59), ScribeWord(text: "tous.", startSeconds: 63, endSeconds: 64),
        ]))
        #expect(position.lostAtMs == 64_000)
    }

    @Test("A session that falls before committing anything leaves what the one before it left")
    func inherited() {
        var position = TranscribedPosition(startMs: 5_000, pendingFromMs: 8_000)
        position.confirm(untilMs: 20_000)
        #expect(position.lostAtMs == 8_000)
        position.apply(.diarized(segmentIndex: 0, words: []))
        #expect(position.lostAtMs == 18_000)
        #expect(TranscribedPosition(startMs: 12_000, pendingFromMs: 8_000).lostAtMs == 12_000)
    }
}
