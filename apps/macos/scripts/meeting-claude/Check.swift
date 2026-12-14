import Foundation
import SouffleCore

/// One model on one meeting, `times` times: each report as it would be read, what it misses or invents, then one row.
/// With the host's key, the real time and price; without, through the `claude` command line, for Anthropic's models only,
/// whose times are not the app's.
func check(name: String, times: Int) async {
    let meeting = URL(fileURLWithPath: CommandLine.arguments[1]).deletingPathExtension().lastPathComponent
    guard let provider = Provider.reports.first(where: { $0.name == name }), let check = ReportCheck.all[meeting] else {
        fatalError("models: \(Provider.reports.map(\.name)), meetings: \(ReportCheck.all.keys.sorted())")
    }
    let request = request(.standard)
    let source = turns.map(\.text).joined(separator: "\n") + "\n" + notes
    var answers: [Provider.Answer] = []
    var (missing, wrong, unreadable) = (0, 0, 0)
    for _ in 0..<times {
        let answer = provider.key != nil
            ? await provider.ask(system: request.system, message: request.user, maxTokens: 16_000, schemaJSON: request.schemaJSON, timeout: 180)
            : through(provider, request)
        answers.append(answer)
        guard let text = answer.text, let written = try? read(text, .standard) else {
            unreadable += 1
            print("unreadable  \(answer.error ?? String((answer.text ?? "").prefix(300)))")
            continue
        }
        let result = check.judge(written, source: source)
        show(written, .standard, seconds: Double(answer.ms) / 1_000)
        result.missing.forEach { print("MISSING  \($0)") }
        result.wrong.forEach { print("WRONG    \($0)") }
        if !result.unheard.isEmpty { print("TO READ  never said as such: \(result.unheard.joined(separator: ", "))") }
        missing += result.missing.count
        wrong += result.wrong.count
    }
    let read = times - unreadable
    let facts = check.expected.count * read
    let seconds = answers.filter { $0.text != nil }.map { Double($0.ms) / 1_000 }.sorted()
    let price = answers.reduce(0) { $0 + $1.cost } / Double(max(read, 1))
    print("\n| Model | Meeting | Facts | Wrong | Unreadable | Half under | $ a report |\n|---|---|---|---|---|---|---|")
    print("| \(name) | \(meeting) | \(facts - missing) of \(facts) | \(wrong) | \(unreadable) | "
        + (seconds.isEmpty ? "—" : String(format: "%.0f s", seconds[seconds.count / 2])) + " | "
        + (provider.key != nil ? String(format: "%.4f", price) : "—") + " |")
}

private func through(_ provider: Provider, _ request: NotesRequest) -> Provider.Answer {
    guard let model = provider.commandLineModel else { fatalError("\(provider.name) needs \(provider.keyName)") }
    let reply = ask(system: request.system, user: request.user, model: model, effort: "low", schema: request.schemaJSON)
    return Provider.Answer(text: reply.text, ms: Int(reply.seconds * 1_000))
}
