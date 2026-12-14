import Foundation
import SouffleCore
import SouffleStorage

setvbuf(stdout, nil, _IOLBF, 0)
let arguments = CommandLine.arguments
if arguments.count == 2, let list = ["all": Scenario.all, "moments": Scenario.moments, "long": Scenario.long][arguments[1]] {
    print(list.map(\.name).joined(separator: " "))
    exit(0)
}
/// Ce qui a été dit avant un arrêt brutal, pour le lancement d'après.
struct Crash: Codable {
    let startUptime: Double
    let heard: [FakeMac.Heard]
}

func conclude(_ name: String, _ verdict: Verdict) -> Never {
    verdict.problems.forEach { print($0) }
    print("\(verdict.problems.isEmpty ? "ok    " : "FAILED") \(name.padding(toLength: 16, withPad: " ", startingAt: 0)) \(verdict.summary)")
    exit(verdict.problems.isEmpty ? 0 : 1)
}

let name = arguments[1]
let directory = URL(fileURLWithPath: arguments[2], isDirectory: true)
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
try FakeScribe.shared.listen(on: UInt16(ProcessInfo.processInfo.environment["BENCH_PORT"] ?? "18999")!)
FakeMac.shared.run()
let databaseURL = directory.appending(path: "bench.db")
let store = try SQLiteMeetingStore(fileURL: databaseURL)
let crashFile = directory.appending(path: "crash.json")

if name == "crash" {
    let bench = await Bench(store: store, databaseURL: databaseURL, access: .souffle(session: "bench"))
    await bench.start()
    await bench.wait(19)
    try JSONEncoder().encode(Crash(startUptime: bench.startUptime, heard: FakeMac.shared.heard)).write(to: crashFile)
    kill(getpid(), SIGKILL)
}
if name == "after-crash" {
    let crash = try JSONDecoder().decode(Crash.self, from: Data(contentsOf: crashFile))
    _ = try await store.markInterruptedRecordings()
    let record = try await store.load(try await store.list()[0].id)!
    // Écrite toutes les 5 s, une phrase validée toutes les 3 s.
    conclude(name, .of(record, heard: crash.heard, startUptime: crash.startUptime, expecting: .init(status: .interrupted, tailMayMiss: 9)))
}

guard let scenario = name == "soak" ? Scenario.soak(seconds: Double(arguments.dropFirst(3).first ?? "600")!)
    : (Scenario.all + Scenario.moments + Scenario.long).first(where: { $0.name == name }) else { fatalError("unknown scenario \(name)") }
/// Les secondes dormies par le Mac : `systemUptime` s'arrête pendant la veille, l'autre horloge avance.
func secondsAsleep() -> Double { Double(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) / 1e9 - Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1e9 }
let asleepBefore = secondsAsleep()
let bench = await Bench(store: store, databaseURL: databaseURL, access: scenario.access)
await scenario.play(bench)
let slept = secondsAsleep() - asleepBefore
guard slept < 1 else {
    print("INVALID  \(name): the Mac slept for \(Int(slept)) s, nothing is proven")
    exit(1)
}
conclude(name, try await bench.verdict(scenario.expected))
