import Foundation
import Testing

/// Sans texte d'usage dans `Resources/Info.plist` (copié par `scripts/bundle.sh`), macOS refuse la permission sans
/// rien demander : pour le son du Mac, le tap livrerait des zéros sans erreur (T2).
@Suite("Usage descriptions")
struct UsageDescriptionTests {
    private static let infoPlist = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Resources/Info.plist")

    @Test(arguments: ["NSMicrophoneUsageDescription", "NSAudioCaptureUsageDescription"])
    func permissionIsExplained(key: String) throws {
        let plist = try #require(NSDictionary(contentsOf: Self.infoPlist))
        let text = try #require(plist[key] as? String)
        #expect(!text.trimmingCharacters(in: .whitespaces).isEmpty)
    }
}
