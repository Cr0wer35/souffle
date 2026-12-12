import Testing
import SouffleCore

@Suite("Which focused field live correction may read")
struct FocusedFieldRuleTests {
    @Test("A text field of the frontmost app is read")
    func plainField() {
        #expect(FocusedFieldRule.allowsReading(subrole: nil, elementPID: 42, frontmostPID: 42))
        #expect(FocusedFieldRule.allowsReading(subrole: "AXTextArea", elementPID: 42, frontmostPID: 42))
    }

    @Test("Password and search fields are never read")
    func excludedSubroles() {
        #expect(!FocusedFieldRule.allowsReading(subrole: "AXSecureTextField", elementPID: 42, frontmostPID: 42))
        #expect(!FocusedFieldRule.allowsReading(subrole: "AXSearchField", elementPID: 42, frontmostPID: 42))
    }

    @Test("A field owned by another app than the frontmost one is not read (a password manager's panel)")
    func otherApp() {
        #expect(!FocusedFieldRule.allowsReading(subrole: nil, elementPID: 7, frontmostPID: 42))
        #expect(!FocusedFieldRule.allowsReading(subrole: nil, elementPID: nil, frontmostPID: 42))
    }
}
