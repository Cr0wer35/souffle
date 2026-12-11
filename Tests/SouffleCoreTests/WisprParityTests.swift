import Foundation
import SouffleCore
import Testing

@Suite("SnippetExpander")
struct SnippetExpanderTests {
    let linkedIn = Snippet(trigger: "mon LinkedIn", expansion: "https://www.linkedin.com/in/mathis")
    let mail = Snippet(trigger: "mon e-mail", expansion: "mathis@example.com")
    let workMail = Snippet(trigger: "mon e-mail pro", expansion: "mathis@work.example")

    @Test("A dictation that is only the trigger becomes the snippet, punctuation dropped")
    func whole() {
        #expect(SnippetExpander.expand("Mon LinkedIn.", with: [linkedIn]) == "https://www.linkedin.com/in/mathis")
    }

    @Test("A trigger inside a sentence is replaced in place")
    func inline() {
        #expect(SnippetExpander.expand("Écris-moi sur mon e-mail, merci.", with: [mail])
                == "Écris-moi sur mathis@example.com, merci.")
    }

    @Test("The longest trigger wins")
    func longest() {
        #expect(SnippetExpander.expand("Voici mon e-mail pro.", with: [mail, workMail]) == "Voici mathis@work.example.")
    }

    @Test("Only whole words match, and $ in the expansion is literal")
    func literal() {
        let price = Snippet(trigger: "prix", expansion: "$10 \\1")
        #expect(SnippetExpander.expand("Les prixfixes, le prix.", with: [price]) == "Les prixfixes, le $10 \\1.")
    }
}

@Suite("Tone")
struct ToneTests {
    @Test("Unknown apps follow the notes family, technical has no tone")
    func families() {
        #expect(AppStyle.neutral.toneFamily == .document)
        #expect(AppStyle.technical.toneFamily == nil)
        #expect(AppStyle.message.defaultTone == .casual)
    }
}

@Suite("DictationInsights")
struct DictationInsightsTests {
    let calendar = Calendar(identifier: .gregorian)
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func record(_ daysAgo: Int, words: Int, speakingMs: Int?, app: String = "Notes") -> DictationRecord {
        DictationRecord(date: now.addingTimeInterval(-Double(daysAgo) * 86_400), appName: app, words: words,
                        latencyMs: 500, speakingMs: speakingMs)
    }

    @Test("Words per minute and time saved against typing at 40 wpm")
    func speed() {
        // 300 mots en 2 minutes : 150 mots/min ; au clavier 7,5 min, gagné 5,5 → 6.
        let insights = DictationInsights(records: [record(0, words: 300, speakingMs: 120_000)], now: now, calendar: calendar)
        #expect(insights.wordsPerMinute == 150)
        #expect(insights.minutesSaved == 6)
    }

    @Test("Streak counts consecutive days up to today or yesterday")
    func streak() {
        let records = [record(1, words: 1, speakingMs: nil), record(2, words: 1, speakingMs: nil), record(4, words: 1, speakingMs: nil)]
        #expect(DictationInsights(records: records, now: now, calendar: calendar).streakDays == 2)
    }

    @Test("Top apps by words, records without duration still counted")
    func apps() {
        let records = [record(0, words: 10, speakingMs: nil, app: "Slack"), record(0, words: 30, speakingMs: nil, app: "Mail"),
                       record(0, words: 5, speakingMs: nil, app: "Slack")]
        let insights = DictationInsights(records: records, now: now, calendar: calendar)
        #expect(insights.topApps.map(\.name) == ["Mail", "Slack"])
        #expect(insights.totalWords == 45)
        #expect(insights.wordsPerMinute == nil)
    }
}
