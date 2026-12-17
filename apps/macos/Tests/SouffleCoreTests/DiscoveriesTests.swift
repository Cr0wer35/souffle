import SouffleCore
import Testing

@Suite("Discoveries")
struct DiscoveriesTests {
    private func discoveries(_ done: Set<Discoveries.Item>, dismissed: Bool = false) -> Discoveries {
        Discoveries(hasRewritten: done.contains(.rewrite), correctionOn: done.contains(.correct),
                    hasMeeting: done.contains(.meeting), hasWords: done.contains(.words), dismissed: dismissed)
    }

    @Test("Each fact ticks its own tile", arguments: Discoveries.Item.allCases)
    func oneFact(item: Discoveries.Item) {
        #expect(discoveries([item]).done == [item])
    }

    @Test("Shown while something is left, and never once dismissed")
    func shown() {
        let all = Set(Discoveries.Item.allCases)
        #expect(discoveries([]).isShown)
        #expect(discoveries(all.subtracting([.meeting])).isShown)
        #expect(!discoveries(all).isShown)
        #expect(discoveries(all).isComplete)
        #expect(!discoveries([], dismissed: true).isShown)
    }

    @Test("Complete without a meeting on a Mac that cannot record one")
    func withoutMeetings() {
        let discoveries = Discoveries(hasRewritten: true, correctionOn: true, hasMeeting: false, hasWords: true, dismissed: false,
                                      canRecordMeetings: false)
        #expect(discoveries.items == [.rewrite, .correct, .words])
        #expect(discoveries.isComplete)
    }
}
