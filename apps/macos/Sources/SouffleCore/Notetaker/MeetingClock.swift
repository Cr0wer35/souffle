import Foundation

/// Position dans une réunion, lisible : « 12:04 », « 1:02:09 » au-delà d'une heure.
public enum MeetingClock {
    public static func label(_ milliseconds: Int) -> String {
        let seconds = max(0, milliseconds) / 1000
        let (hours, minutes, rest) = (seconds / 3600, seconds / 60 % 60, seconds % 60)
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, rest)
            : String(format: "%02d:%02d", minutes, rest)
    }
}
