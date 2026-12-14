import Foundation

/// L'horloge des réunions, en secondes. Elle avance aussi pendant que le Mac dort, à la différence de `systemUptime` : capot
/// fermé dix minutes, il manque dix minutes, et la transcription le dit.
enum RecordingClock {
    static var now: Double { Double(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) / 1_000_000_000 }
}
