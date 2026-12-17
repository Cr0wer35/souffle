import Foundation
import SouffleCore

/// What the app would paste (`DictationPipeline`), or why it would paste nothing.
enum Written { case pasted(String), nothing(String) }

func write(_ entry: Entry) async -> (Written, ms: Int) {
    let spoken = entry.isCommand ? entry.said : SpokenCommands.apply(entry.said)
    let over = !entry.isCommand && SelectionDictation.applies(selectedText: entry.field.selected, bundleID: entry.field.bundleID, isWeb: false)
    let system = entry.isCommand ? DictationPrompt.command : DictationPrompt.system(overSelection: over)
    let message = entry.isCommand
        ? DictationPrompt.commandMessage(instruction: spoken, field: entry.field, style: entry.style, tone: entry.tone, dictionary: entry.dictionary)
        : DictationPrompt.message(transcript: spoken, field: entry.field, style: entry.style, tone: entry.tone,
                                  dictionary: entry.dictionary, snippetTriggers: entry.snippets.map(\.trigger))
    let (answer, ms) = await ask(system: system, message: message)
    guard let answer else { return (.nothing("no answer"), ms) }
    func fit(_ text: String) -> String { Typography.fit(text, after: entry.field.before) }
    if entry.isCommand { return (.pasted(entry.field.selected.isEmpty ? fit(answer) : answer), ms) }
    switch over ? SelectionDictation.Reply(answer) : .dictation(answer) {
    case nil: return (.nothing("an empty rewriting"), ms)
    case .rewrite(let text): return (.pasted(text), ms)
    case .dictation(let text):
        return (.pasted(SnippetExpander.expand(fit(SpokenCommands.restoringEdgeBreaks(of: spoken, in: text)), with: entry.snippets)), ms)
    }
}

/// What the relay puts on the app's request (`apps/api/src/relay/anthropic.rs`): here the key is the one in the environment.
func headers(for model: FormattingModel) -> [String: String] {
    var headers = ["content-type": "application/json", "x-api-key": key, "anthropic-version": "2026-10-21"]
    if model.acceptsServerFallback { headers["anthropic-beta"] = "server-side-fallback-2026-07-01" }
    return headers
}

/// The app's request, straight to Anthropic.
func ask(system: String, message: String) async -> (String?, Int) {
    var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!, timeoutInterval: 30)
    request.httpMethod = "POST"
    headers(for: model).forEach { request.setValue($1, forHTTPHeaderField: $0) }
    request.httpBody = try? JSONSerialization.data(withJSONObject: AnthropicRequest.body(
        system: system, userMessage: message, model: model, maxTokens: 8_000, disablesThinking: model.allowsDisablingThinking))
    let start = Date()
    guard let (data, response) = try? await URLSession.shared.data(for: request) else { return (nil, 0) }
    let ms = Int(Date().timeIntervalSince(start) * 1_000)
    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
    switch AnthropicResponse(status: status, data: data) {
    case .text(let text), .cutOff(let text): return (text, ms)
    case .failed: print("error  HTTP \(status)"); return (nil, ms)
    case .refused, .empty: return (nil, ms)
    }
}

let key = ProcessInfo.processInfo.environment["ANTHROPIC_API_KEY"]!
let model: FormattingModel = CommandLine.arguments[3] == "careful" ? .careful : .fast
let entries = try load(CommandLine.arguments[1])
let times = Int(CommandLine.arguments[2]) ?? 1
let jobs = entries.flatMap { Array(repeating: $0, count: times) }

var right: [String: Int] = [:], all: [String: Int] = [:], durations: [Int] = []
/// Four at a time: quick enough, and the times stay those of a call alone.
for start in stride(from: 0, to: jobs.count, by: 4) {
    let batch = Array(jobs[start..<min(start + 4, jobs.count)])
    let results = await withTaskGroup(of: (Int, Written, Int).self) { group in
        for (index, entry) in batch.enumerated() { group.addTask { let (written, ms) = await write(entry); return (index, written, ms) } }
        return await group.reduce(into: []) { $0.append($1) }.sorted { $0.0 < $1.0 }
    }
    for (index, written, ms) in results {
        let entry = batch[index]
        all[entry.kind, default: 0] += 1
        durations.append(ms)
        let (text, wrong): (String, String?) = switch written {
        case .pasted(let text): (text, fault(text, of: entry))
        case .nothing(let reason): ("", reason)
        }
        if let wrong { print("wrong  [\(entry.style.rawValue) \(entry.kind)] \(wrong)\n    \(entry.said)\n    \(text.debugDescription)") } else { right[entry.kind, default: 0] += 1 }
    }
}
print("\n\(model.rawValue), \(jobs.count) dictations\n| Kind | Right | Of |\n|---|---|---|")
for (kind, count) in all.sorted(by: { $0.key < $1.key }) { print("| \(kind) | \(right[kind] ?? 0) | \(count) |") }
print("| **All** | \(right.values.reduce(0, +)) | \(jobs.count) |")
durations.sort()
print("\nHalf under \(durations[durations.count / 2]) ms, 95 % under \(durations[min(durations.count - 1, durations.count * 95 / 100)]) ms")
