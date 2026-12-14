import Foundation
import SouffleCore

struct Entry {
    let app: AppStyle
    let kind: String
    let typed: String
    var accepted: [String] = []
    var isRight: Bool { accepted.isEmpty }
}

func load(_ path: String) throws -> [Entry] {
    var entries: [Entry] = []
    var header = ("", "")
    for line in try String(contentsOfFile: path, encoding: .utf8).split(separator: "\n") {
        if line.hasPrefix("> ") {
            entries.append(Entry(app: AppStyle(rawValue: header.0)!, kind: header.1, typed: String(line.dropFirst(2))))
        } else if line.hasPrefix("< ") {
            entries[entries.count - 1].accepted.append(String(line.dropFirst(2)))
        } else {
            let parts = line.split(separator: " ")
            header = (String(parts[0]), String(parts[1]))
        }
    }
    return entries
}

/// Same model, same effort, no thinking, as `LiveCorrector`, through the `claude` command line.
func askClaude(_ entry: Entry) -> String? {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = ["claude", "-p", "--safe-mode", "--setting-sources", "", "--permission-mode", "default",
                         "--model", FormattingModel.fast.rawValue, "--effort", "low", "--tools", "", "--strict-mcp-config",
                         "--no-session-persistence", "--disable-slash-commands", "--system-prompt", CorrectionPrompt.system(extras),
                         message(entry)]
    let own = ProcessInfo.processInfo.environment
    process.environment = ["HOME": own["HOME"]!, "PATH": own["PATH"]!, "USER": own["USER"] ?? "", "MAX_THINKING_TOKENS": "0"]
    process.standardInput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    let output = Pipe()
    process.standardOutput = output
    guard (try? process.run()) != nil else { return nil }
    let data = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return process.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : nil
}

func message(_ entry: Entry) -> String { CorrectionPrompt.userMessage(block: entry.typed, style: entry.app) }

func plain(_ text: String) -> String {
    text.replacingOccurrences(of: "’", with: "'").replacingOccurrences(of: "\u{00A0}", with: " ")
        .replacingOccurrences(of: "\u{202F}", with: " ")
}

enum Outcome: String, CaseIterable {
    /// Ce qu'il fallait, ou rien quand il n'y avait rien à faire.
    case right
    /// Une faute laissée, rien d'abîmé.
    case missed
    /// Un changement qui n'était pas demandé : le pire, celui qui fait couper la fonction.
    case wrong
    /// Seulement l'apostrophe ou la sorte d'espace : un soulignement pour rien.
    case noise
    case unreadable
}

func judge(_ entry: Entry, _ answer: String?) -> (Outcome, String) {
    guard let answer, let parsed = CorrectionReply.parse(answer) else { return (.unreadable, answer ?? "no answer") }
    let block = TextBlock(text: entry.typed, utf16Range: 0..<entry.typed.utf16.count)
    let reply = CorrectionRestraint.apply(parsed, to: block, style: entry.app, extras: extras)
    let diff = CorrectionDiff(original: entry.typed, corrected: reply.corrected)
    // Ce que la machine refuse de montrer.
    let shown = reply.shouldCorrect && !diff.isEmpty && diff.keepsLineBreaks && !diff.isRewrite ? reply.corrected : entry.typed
    if entry.isRight {
        if shown == entry.typed { return (.right, shown) }
        return (plain(shown) == plain(entry.typed) ? .noise : .wrong, shown)
    }
    if entry.accepted.contains(where: { plain($0) == plain(shown) }) { return (.right, shown) }
    // Chaque mot changé est-il dans une correction acceptée ?
    let wanted = entry.accepted.map { accepted in Set(CorrectionDiff(original: plain(entry.typed), corrected: plain(accepted)).changes.map { "\($0.utf16Range) \($0.replacement)" }) }
    let got = Set(CorrectionDiff(original: plain(entry.typed), corrected: plain(shown)).changes.map { "\($0.utf16Range) \($0.replacement)" })
    return (wanted.contains { got.isSubset(of: $0) } ? .missed : .wrong, shown)
}

/// `punctuation`, `negation`, ou les deux : ce que la personne a choisi en plus des fautes.
let extras: CorrectionExtras = {
    let names = CommandLine.arguments.dropFirst(3).joined(separator: " ")
    var extras: CorrectionExtras = []
    if names.contains("punctuation") { extras.insert(.punctuation) }
    if names.contains("negation") { extras.insert(.negation) }
    return extras
}()
let entries = try load(CommandLine.arguments[1])
let times = Int(CommandLine.arguments[2]) ?? 1
let jobs = entries.flatMap { Array(repeating: $0, count: times) }
let lock = NSLock()
var results = [(Outcome, String)?](repeating: nil, count: jobs.count)
/// `BENCH_MODEL`: one of `Provider.correction`, called straight at its host, one line after the other so that the times are honest.
let provider = ProcessInfo.processInfo.environment["BENCH_MODEL"].map { name in
    Provider.correction.first { $0.name == name } ?? { fatalError("unknown model: \(Provider.correction.map(\.name).joined(separator: ", "))") }()
}
var answers: [Provider.Answer] = []
if let provider {
    for (index, entry) in jobs.enumerated() {
        let answer = await provider.ask(system: CorrectionPrompt.system(extras), message: message(entry),
                                        maxTokens: entry.typed.utf16.count / 2 + 256)
        if let error = answer.error { print("error  \(error)") }
        answers.append(answer)
        results[index] = judge(entry, answer.text)
    }
} else {
    let queue = OperationQueue()
    queue.maxConcurrentOperationCount = 8
    for (index, entry) in jobs.enumerated() {
        queue.addOperation {
            let result = judge(entry, askClaude(entry))
            lock.withLock { results[index] = result }
        }
    }
    queue.waitUntilAllOperationsAreFinished()
}

var byKind: [String: [Outcome: Int]] = [:]
var total: [Outcome: Int] = [:]
for (entry, result) in zip(jobs, results) {
    let (outcome, shown) = result!
    byKind[entry.kind, default: [:]][outcome, default: 0] += 1
    total[outcome, default: 0] += 1
    if outcome != .right { print("\(outcome.rawValue)  [\(entry.app.rawValue) \(entry.kind)]\n    \(entry.typed)\n    \(shown)") }
}
func row(_ name: String, _ counts: [Outcome: Int]) -> String {
    "| \(name) | " + Outcome.allCases.map { String(counts[$0] ?? 0) }.joined(separator: " | ") + " |"
}
print("\n\(CorrectionPrompt.version), extras \(extras.rawValue), \(jobs.count) answers\n| Kind | " + Outcome.allCases.map(\.rawValue).joined(separator: " | ") + " |\n|---|" + String(repeating: "---|", count: Outcome.allCases.count))
byKind.sorted { $0.key < $1.key }.forEach { print(row($0.key, $0.value)) }
print(row("**All**", total))
if let provider {
    let times = answers.filter { $0.text != nil }.map(\.ms).sorted()
    guard !times.isEmpty else { exit(1) }
    func count(_ outcome: Outcome) -> Int { total[outcome] ?? 0 }
    print("\n| Model | Right | Missed | Wrong | Unreadable | Half under | 95 % under | $ per 1,000 |\n|---|---|---|---|---|---|---|---|")
    print("| \(provider.name) | \(count(.right)) of \(jobs.count) | \(count(.missed)) | \(count(.wrong) + count(.noise)) | \(count(.unreadable)) | "
        + "\(times[times.count / 2]) ms | \(times[min(times.count - 1, times.count * 95 / 100)]) ms | "
        + String(format: "%.3f |", answers.reduce(0) { $0 + $1.cost } * 1_000 / Double(times.count)))
}
