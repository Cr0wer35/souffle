import Foundation

/// Autour d'une table, ou l'appel fini, personne ne touche au Mac : il ne doit s'endormir ni pendant qu'il écoute, ni avant
/// que la réunion et ses notes soient écrites. N'empêche que la veille automatique ; l'écran s'éteint comme d'habitude.
struct StayAwake {
    private let activity: any NSObjectProtocol

    init(_ reason: String) {
        activity = ProcessInfo.processInfo.beginActivity(options: .idleSystemSleepDisabled, reason: reason)
    }

    func end() { ProcessInfo.processInfo.endActivity(activity) }
}
