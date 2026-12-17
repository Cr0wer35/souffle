import Foundation

/// Every choice of the app: its three sockets, the languages of Réglages (« Détection automatique » is none), with and without
/// hesitations. What the app adds by itself, the dictionary's words and the token, is asked for, then left out.
struct Case: Encodable {
    let purpose: String
    let language: String?
    let removesFillers: Bool
    let settings: [[String]]

    enum CodingKeys: String, CodingKey {
        case purpose, language, settings
        case removesFillers = "removes_fillers"
    }
}

let purposes: [ElevenLabsRequest.Purpose] = [.dictation, .meeting(.microphone), .meeting(.system)]
let addedByTheApp: Set = ["keyterms", "token"]
var cases: [Case] = []
for purpose in purposes {
    for language in [nil, "fr", "en"] {
        for removesFillers in [false, true] {
            let request = ElevenLabsRequest(purpose: purpose, languageCode: language, keyterms: ["Souffle", "C++"],
                                            removesFillers: removesFillers)
            let url = request.urlRequest(token: "a-token").url!
            let sent = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!
            cases.append(Case(purpose: TranscriptionTokenRequest(purpose: purpose, tokenId: UUID()).purpose,
                              language: language, removesFillers: removesFillers,
                              settings: sent.filter { !addedByTheApp.contains($0.name) }.map { [$0.name, $0.value!] }))
        }
    }
}

let encoder = JSONEncoder()
encoder.outputFormatting = [.sortedKeys]
let lines = try cases.map { "  " + String(decoding: try encoder.encode($0), as: UTF8.self) }
print("[\n" + lines.joined(separator: ",\n") + "\n]")
