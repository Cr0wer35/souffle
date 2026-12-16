import Foundation
import Testing
@testable import SouffleCore

@Suite("AppVersion")
struct AppVersionTests {
    @Test("Versions compare number by number, not letter by letter")
    func order() throws {
        let read = { (text: String) in try #require(AppVersion(text)) }
        #expect(try read("0.1.0") < read("0.2.0"))
        #expect(try read("0.9.0") < read("0.10.0"))
        #expect(try read("0.9.9") < read("1.0.0"))
        #expect(try !(read("1.2.3") < read("1.2.3")))
        #expect(try read("12.0.4").description == "12.0.4")
    }

    @Test("What is not three plain numbers is no version", arguments: ["", "1.2", "1.2.3.4", "1.2.x", "-1.0.0", "+1.0.0", "1.0.0 ", "1..0", "99999999999999999999.0.0"])
    func refused(text: String) {
        #expect(AppVersion(text) == nil)
    }

    @Test("Only a newer version is told; nothing, the same, an older one or an unreadable answer stay silent")
    func newer() {
        let found = { (json: String, current: String) in AppVersion.newer(than: current, in: Data(json.utf8))?.description }
        #expect(found(#"{"version":"0.2.0"}"#, "0.1.0") == "0.2.0")
        #expect(found(#"{"version":"0.1.0"}"#, "0.1.0") == nil)
        #expect(found(#"{"version":"0.1.0"}"#, "0.2.0") == nil)
        #expect(found(#"{"version":null}"#, "0.1.0") == nil)
        #expect(found("<html>", "0.1.0") == nil)
        #expect(found(#"{"version":"0.2.0"}"#, "0.0.0") == nil, "a development build has no version of its own")
    }
}
