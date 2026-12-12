import Testing
import SouffleCore

@Suite("CorrectionStepBack")
struct CorrectionStepBackTests {
    /// `#expect` ne peut pas appeler une méthode qui modifie sa valeur.
    static func ignore(_ rule: inout CorrectionStepBack, in app: String, at time: Double) -> Bool {
        rule.ignored(in: app, at: time)
    }

    @Test("Everything ignored for 10 minutes in one app (3 at least): that app steps back, once")
    func stepsBack() {
        var rule = CorrectionStepBack()
        #expect(!Self.ignore(&rule, in: "com.apple.Mail", at: 0))
        #expect(!Self.ignore(&rule, in: "com.apple.mail", at: 300))
        #expect(!Self.ignore(&rule, in: "com.apple.mail", at: 599))
        #expect(Self.ignore(&rule, in: "com.apple.mail", at: 600))
        #expect(rule.steppedBack == ["com.apple.mail"])
        #expect(!Self.ignore(&rule, in: "com.apple.mail", at: 1_300))
    }

    @Test("Ten minutes are not enough with fewer than 3 ignored")
    func fewIgnored() {
        var rule = CorrectionStepBack()
        _ = rule.ignored(in: "com.apple.Notes", at: 0)
        #expect(!Self.ignore(&rule, in: "com.apple.Notes", at: 900))
        #expect(Self.ignore(&rule, in: "com.apple.Notes", at: 901))
    }

    @Test("One accept starts the count again; apps are counted apart")
    func accepted() {
        var rule = CorrectionStepBack()
        _ = rule.ignored(in: "com.apple.mail", at: 0)
        _ = rule.ignored(in: "com.apple.mail", at: 100)
        _ = rule.ignored(in: "com.apple.Notes", at: 100)
        rule.accepted(in: "com.apple.mail")
        #expect(!Self.ignore(&rule, in: "com.apple.mail", at: 700))
        #expect(!Self.ignore(&rule, in: "com.apple.Notes", at: 650))
        #expect(Self.ignore(&rule, in: "com.apple.Notes", at: 750))
    }

    @Test("An app already stepped back (remembered across launches) never steps back again")
    func remembered() {
        var rule = CorrectionStepBack(steppedBack: ["com.apple.mail"])
        for time in stride(from: 0.0, through: 1_200, by: 100) {
            #expect(!Self.ignore(&rule, in: "com.apple.Mail", at: time))
        }
    }
}
