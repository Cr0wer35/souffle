import Foundation
import Testing

/// Les textes de l'interface, lus dans les sources : devant « : ; ? ! » et dans les guillemets, l'espace est insécable.
/// Sinon le signe passe seul à la ligne dès que la fenêtre rétrécit.
@Suite("Interface typography")
struct InterfaceTypographyTests {
    /// Requêtes SQL, consignes envoyées à Claude, journaux et outils de mesure : jamais lus dans l'interface.
    private static let notShown = ["SouffleStorage/", "Prompt.swift", "Probe/", "Probe.swift", "ScreenRenderer.swift", "AppStyle.swift"]

    @Test("No ordinary space before a high sign or inside French quotes")
    func spaces() throws {
        let package = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let sources = package.appending(path: "Sources")
        let files = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
            .compactMap { $0 as? URL }.filter { file in
                file.pathExtension == "swift" && !Self.notShown.contains { file.path.contains($0) }
            }
        #expect(files.count > 100)
        var faults: [String] = []
        for file in files {
            for (index, line) in try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n").enumerated() {
                let code = line.trimmingCharacters(in: .whitespaces)
                guard !code.hasPrefix("//"), !code.contains("Log.") else { continue }
                for text in Self.texts(in: code) where text.contains(#/[ ][:;?!]([\s…]|$)|[ ]»|«[ ]/#) {
                    faults.append("\(file.lastPathComponent):\(index + 1): \(text)")
                }
            }
        }
        #expect(faults.isEmpty, "\(faults.joined(separator: "\n"))")
    }

    @Test("The reader of string literals skips what is computed inside them")
    func reader() {
        #expect(Self.texts(in: #"Text("Voix \(a ? "une" : "deux") : fin") // "non""#) == ["une", "deux", "Voix … : fin"])
    }

    /// Les textes entre guillemets d'une ligne ; ce qui est calculé (`\(…)`) y devient « … ».
    static func texts(in line: String) -> [String] {
        var found: [String] = [], open: [String] = [], depths: [Int] = []
        let characters = Array(line)
        var index = 0
        var isText: Bool { open.count > depths.count }
        while index < characters.count {
            let character = characters[index]
            if isText, character == "\\", index + 1 < characters.count {
                if characters[index + 1] == "(" { open[open.count - 1] += "…"; depths.append(1) }
                index += 2
                continue
            }
            switch character {
            case "\"":
                if isText { found.append(open.removeLast()) } else { open.append("") }
            case "(" where !isText && !depths.isEmpty: depths[depths.count - 1] += 1
            case ")" where !isText && !depths.isEmpty:
                depths[depths.count - 1] -= 1
                if depths.last == 0 { depths.removeLast() }
            case "/" where !isText && open.isEmpty && index + 1 < characters.count && characters[index + 1] == "/": return found
            default: if isText { open[open.count - 1].append(character) }
            }
            index += 1
        }
        return found
    }
}
