import Foundation
import SouffleCore

func load(_ path: String) throws -> (turns: [SpeakerTurn], notes: String) {
    let parts = try String(contentsOfFile: path, encoding: .utf8).components(separatedBy: "\n---\n")
    let turns = parts[0].split(separator: "\n").filter { !$0.hasPrefix("#") }.map { line in
        let fields = line.split(separator: " ", maxSplits: 3)
        let (start, text) = (Int(fields[2])! * 1000, String(fields[3]))
        return SpeakerTurn(source: fields[0] == "mic" ? .microphone : .system, speakerIndex: Int(fields[1]),
                           startMs: start, endMs: start + text.split(separator: " ").count * 330, text: text)
    }
    return (turns, parts[1])
}

func ask(system: String, user: String, model: String, effort: String, schema: String? = nil) -> (text: String, seconds: Double) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = ["claude", "-p", "--safe-mode", "--setting-sources", "", "--permission-mode", "default",
                         "--model", model, "--effort", effort, "--tools", "", "--strict-mcp-config",
                         "--no-session-persistence", "--disable-slash-commands", "--system-prompt", system]
        + (schema.map { ["--output-format", "json", "--json-schema", $0] } ?? []) + [user]
    let own = ProcessInfo.processInfo.environment
    process.environment = ["HOME": own["HOME"]!, "PATH": own["PATH"]!, "USER": own["USER"] ?? ""]
    if model == FormattingModel.fast.rawValue, schema == nil { process.environment?["MAX_THINKING_TOKENS"] = "0" }
    process.standardInput = FileHandle.nullDevice
    let output = Pipe()
    process.standardOutput = output
    let started = Date()
    try! process.run()
    let data = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    if schema != nil, let reply = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let structured = reply["structured_output"],
       let json = try? JSONSerialization.data(withJSONObject: structured) {
        return (String(decoding: json, as: UTF8.self), Date().timeIntervalSince(started))
    }
    return (String(decoding: data, as: UTF8.self), Date().timeIntervalSince(started))
}

let (turns, notes) = try load(CommandLine.arguments[1])
let arguments = CommandLine.arguments.dropFirst(2)
let style = arguments.first.flatMap { $0.hasPrefix("--style=") ? ReportStyle(rawValue: String($0.dropFirst(8))) : nil }
let typed = style == nil ? arguments.map { MeetingQuestion.typed($0) } : []

func request(_ recipe: ReportRecipe) -> NotesRequest {
    MeetingNotesPrompt.make(turns: turns, userNotes: notes, platform: .meet, startedAt: Date(), languageCode: "fr", recipe: recipe)
}

func read(_ text: String, _ recipe: ReportRecipe) throws -> MeetingNotes {
    let json = text.drop { $0 != "{" }.reversed().drop { $0 != "}" }.reversed()
    return try MeetingNotesParser.parse(String(json), userNotes: notes, recipe: recipe)
}

func report(_ recipe: ReportRecipe) throws {
    let request = request(recipe)
    // L'app impose le schéma par l'API ; la ligne de commande aussi, à sa façon.
    let reply = ask(system: request.system, user: request.user, model: FormattingModel.careful.rawValue, effort: "low", schema: request.schemaJSON)
    show(try read(reply.text, recipe), recipe, seconds: reply.seconds)
}

func show(_ written: MeetingNotes, _ recipe: ReportRecipe, seconds: Double) {
    func line(_ text: String, _ fromNote: String?, _ atMs: Int?) {
        print("  \(fromNote == nil ? "•" : "✎") \(fromNote.map { text.replacingOccurrences(of: $0, with: "[\($0)]") } ?? text)  \(atMs.map(MeetingClock.label) ?? "")")
    }
    print("\n== \(recipe.style.rawValue) \(recipe.instructions) · \(written.title) (\(Int(seconds)) s)")
    for part in written.parts {
        switch part {
        case .summary(let text): print("Résumé\n  \(text)")
        case .decisions(let points): print("Décisions"); points.forEach { line($0.text, $0.fromNote, $0.atMs) }
        case .actions(let actions):
            print("Qui fait quoi")
            actions.forEach { line($0.text + " — " + [$0.owner, $0.due].compactMap { $0 }.joined(separator: ", "), $0.fromNote, $0.atMs) }
        case .openQuestions(let points): print("Resté ouvert"); points.forEach { line($0.text, $0.fromNote, $0.atMs) }
        case .section(let section): print(section.title); section.points.forEach { line($0.text, $0.fromNote, $0.atMs) }
        }
    }
}

if arguments.first == "--check" {
    await check(name: arguments.dropFirst().first ?? "opus", times: arguments.dropFirst(2).first.flatMap { Int($0) } ?? 1)
    exit(0)
}
if let style {
    let instructions = arguments.dropFirst().joined(separator: " ")
    try report(ReportRecipe(style, instructions: instructions))
    exit(0)
}
if typed.isEmpty { try report(.standard) }

let questions = typed.isEmpty ? MeetingQuestion.shortcuts(isLive: true) + MeetingQuestion.shortcuts(isLive: false) + [
    .typed("Quel est le préavis de l’hébergeur ?"), .typed("Combien coûte la photographe ?"), .typed("Le devis est gratuit ?"),
    .typed("C’est quand la formation et avec qui ?"),
] : Array(typed)
for question in questions {
    let request = question.request(turns: turns, names: [:], userNotes: notes, earlier: [], isLive: question == .missed)
    for model in FormattingModel.allCases {
        let reply = ask(system: request.system, user: request.meeting + "\n" + request.question, model: model.rawValue, effort: "low")
        print("\n== \(question.title) · \(model.label) (\(String(format: "%.1f", reply.seconds)) s)\n\(MeetingAnswer(reply.text).text)")
    }
}
