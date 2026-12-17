import Testing
import SouffleCore

@Suite("LiveCorrectionAppRules")
struct LiveCorrectionAppRulesTests {
    @Test("Prose apps on by default, including AI chat apps")
    func defaultsOn() {
        let rules = LiveCorrectionAppRules()
        for id in ["com.apple.Notes", "com.apple.mail", "com.apple.Safari", "com.apple.MobileSMS",
                   "com.anthropic.claudefordesktop", "com.tinyspeck.slackmacgap"] {
            #expect(rules.isEnabled(bundleID: id), "\(id)")
        }
    }

    @Test("Terminals and code editors off by default, matched by lowercased prefix")
    func defaultsOff() {
        let rules = LiveCorrectionAppRules()
        for id in ["com.apple.Terminal", "com.googlecode.iterm2", "co.zeit.hyperterm", "dev.warp.Warp-Stable",
                   "com.microsoft.VSCodeInsiders", "com.jetbrains.intellij", "com.stablyai.orca", "com.todesktop.230313mzl4w4u92"] {
            #expect(!rules.isEnabled(bundleID: id), "\(id)")
        }
    }

    @Test("Password managers are never read, even when turned on by hand")
    func blocked() {
        let rules = LiveCorrectionAppRules(choices: ["com.1password.1password": .mode(.discreet), "com.bitwarden.desktop": .mode(.suggestion)])
        #expect(!rules.isEnabled(bundleID: "com.1password.1password"))
        #expect(!rules.isEnabled(bundleID: "com.bitwarden.desktop"))
        #expect(!rules.isEnabled(bundleID: "com.apple.Passwords"))
        for id in ["me.proton.pass.electron", "com.nordsec.nordpass", "com.keepersecurity.passwordmanager", "in.sinew.Enpass-Desktop",
                   "com.SiberSystems.RoboForm", "pw.buttercup.desktop", "net.antelle.keeweb", "com.hicknhacksoftware.MacPass",
                   "io.ente.auth.mac", "org.keepassx.keepassxc"] {
            #expect(!rules.canChoose(for: id), "\(id)")
        }
    }

    @Test("The password and unlock windows of macOS are never read nor offered")
    func systemPrompts() {
        let rules = LiveCorrectionAppRules()
        for id in ["com.apple.SecurityAgent", "com.apple.loginwindow", "com.apple.LocalAuthentication.UIAgent"] {
            #expect(!rules.isEnabled(bundleID: id), "\(id)")
            #expect(!rules.canChoose(for: id), "\(id)")
        }
    }

    @Test("Souffle's own fields (meeting titles, searches, dictionary) are never read, even when turned on by hand")
    func ownFields() {
        let rules = LiveCorrectionAppRules(choices: ["com.cr0wer35.souffle": .mode(.discreet)])
        #expect(!rules.isEnabled(bundleID: "com.cr0wer35.souffle"))
        #expect(!rules.canChoose(for: "com.cr0wer35.Souffle"))
        #expect(!rules.allowsAccept(frontmostBundleID: "com.cr0wer35.souffle", suggestionBundleID: "com.cr0wer35.souffle"))
    }

    @Test("A user choice wins over the default, whatever its case")
    func overrides() {
        let rules = LiveCorrectionAppRules(choices: ["com.stablyai.Orca": .mode(.onDemand), "com.apple.Notes": .never])
        #expect(rules.isEnabled(bundleID: "com.stablyai.orca"))
        #expect(!rules.isEnabled(bundleID: "com.apple.notes"))
    }

    @Test("Unknown app (no bundle ID): off")
    func noBundle() {
        #expect(!LiveCorrectionAppRules().isEnabled(bundleID: nil))
    }

    @Test("Each app has its mode: its own choice, otherwise the default mode; « Jamais » is no mode")
    func modes() {
        let rules = LiveCorrectionAppRules(choices: ["com.apple.Mail": .mode(.suggestion), "com.apple.Notes": .never,
                                                     "com.apple.Terminal": .mode(.onDemand)],
                                           defaultMode: .discreet)
        #expect(rules.mode(for: "com.apple.mail") == .suggestion)
        #expect(rules.mode(for: "com.apple.notes") == nil)
        #expect(rules.mode(for: "com.apple.Safari") == .discreet)
        #expect(rules.mode(for: "com.apple.Terminal") == .onDemand)
        #expect(rules.mode(for: "com.googlecode.iterm2") == nil)
        #expect(LiveCorrectionAppRules().mode(for: "com.apple.Safari") == CorrectionMode.default)
    }

    @Test("What the settings show for an app: its choice, or what applies without one")
    func choice() {
        let rules = LiveCorrectionAppRules(choices: ["com.apple.Notes": .never], defaultMode: .suggestion)
        #expect(rules.choice(for: "com.apple.notes") == .never)
        #expect(rules.choice(for: "com.apple.Safari") == .mode(.suggestion))
        #expect(rules.choice(for: "com.apple.Terminal") == .never)
        #expect(rules.choice(for: "com.1password.1password") == .never)
        #expect(!rules.canChoose(for: "com.1password.1password"))
        #expect(rules.canChoose(for: "com.apple.Terminal"))
    }

    @Test("A stored choice reads back; an unknown one is ignored")
    func stored() {
        for choice in [AppChoice.never] + CorrectionMode.offered.map(AppChoice.mode) {
            #expect(AppChoice(storedValue: choice.storedValue) == choice)
        }
        #expect(AppChoice(storedValue: "loud") == nil)
    }

    @Test("Accept only in the app the suggestion was made for, and only if that app is still enabled")
    func accept() {
        let rules = LiveCorrectionAppRules()
        #expect(rules.allowsAccept(frontmostBundleID: "com.apple.Notes", suggestionBundleID: "com.apple.Notes"))
        #expect(!rules.allowsAccept(frontmostBundleID: "com.1password.1password", suggestionBundleID: "com.apple.Notes"))
        #expect(!rules.allowsAccept(frontmostBundleID: "com.apple.mail", suggestionBundleID: "com.apple.Notes"))
        #expect(!rules.allowsAccept(frontmostBundleID: nil, suggestionBundleID: nil))
        let off = LiveCorrectionAppRules(choices: ["com.apple.notes": .never])
        #expect(!off.allowsAccept(frontmostBundleID: "com.apple.Notes", suggestionBundleID: "com.apple.Notes"))
    }
}
