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
        let rules = LiveCorrectionAppRules(overrides: ["com.1password.1password": true, "com.bitwarden.desktop": true])
        #expect(!rules.isEnabled(bundleID: "com.1password.1password"))
        #expect(!rules.isEnabled(bundleID: "com.bitwarden.desktop"))
        #expect(!rules.isEnabled(bundleID: "com.apple.Passwords"))
    }

    @Test("A user choice wins over the default, whatever its case")
    func overrides() {
        let rules = LiveCorrectionAppRules(overrides: ["com.stablyai.Orca": true, "com.apple.Notes": false])
        #expect(rules.isEnabled(bundleID: "com.stablyai.orca"))
        #expect(!rules.isEnabled(bundleID: "com.apple.notes"))
    }

    @Test("Unknown app (no bundle ID): off")
    func noBundle() {
        #expect(!LiveCorrectionAppRules().isEnabled(bundleID: nil))
    }
}
