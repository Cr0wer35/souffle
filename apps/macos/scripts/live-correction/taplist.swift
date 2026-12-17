// Lists every event tap on this Mac, for the live-correction stress protocol (tasks/live-correction/plan.md).
// Only reads CGGetEventTapList: creates no tap and posts no event.
// Usage, from the repository root: swift apps/macos/scripts/live-correction/taplist.swift
import CoreGraphics
import Darwin

func processName(_ pid: pid_t) -> String {
    var buffer = [CChar](repeating: 0, count: 256)
    guard proc_name(pid, &buffer, UInt32(buffer.count)) > 0 else { return "?" }
    return String(cString: buffer)
}

func location(_ tapPoint: CGEventTapLocation) -> String {
    switch tapPoint {
    case .cghidEventTap: return "hid"
    case .cgSessionEventTap: return "session"
    case .cgAnnotatedSessionEventTap: return "annotated"
    @unknown default: return "other"
    }
}

func microseconds(_ value: Float) -> String {
    String(Int(value.rounded()))
}

var count: UInt32 = 0
guard CGGetEventTapList(0, nil, &count) == .success else {
    print("CGGetEventTapList failed")
    exit(1)
}
guard count > 0 else {
    print("no taps listed")
    exit(0)
}
var taps = [CGEventTapInformation](repeating: CGEventTapInformation(), count: Int(count))
guard CGGetEventTapList(count, &taps, &count) == .success else {
    print("CGGetEventTapList failed")
    exit(1)
}

print(["pid", "process", "enabled", "mode", "location", "mask", "minUs", "avgUs", "maxUs"].joined(separator: "\t"))
for tap in taps.prefix(Int(count)) {
    let mode = tap.options == .listenOnly ? "listen" : "filter"
    print([
        String(tap.tappingProcess), processName(tap.tappingProcess), String(tap.enabled), mode, location(tap.tapPoint),
        "0x" + String(tap.eventsOfInterest, radix: 16), microseconds(tap.minUsecLatency),
        microseconds(tap.avgUsecLatency), microseconds(tap.maxUsecLatency),
    ].joined(separator: "\t"))
}
