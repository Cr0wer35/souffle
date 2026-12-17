import CoreAudio
import Foundation

/// Un client du serveur audio : quel processus, et s'il enregistre (micro) ou joue du son en ce moment.
struct AudioProcess: Sendable, Equatable {
    let objectID: AudioObjectID
    let pid: pid_t
    /// Absent pour les processus sans bundle (démons).
    let bundleID: String?
    let isRunningInput: Bool
    let isRunningOutput: Bool
}

/// Les objets « processus » du serveur audio : qui utilise le micro, qui joue du son.
/// Lecture seule, censée ne demander aucune permission (hypothèse vérifiée par le probe).
/// Appels bloquants : jamais sur le thread principal.
enum AudioProcessList {
    /// Tous les processus connectés au serveur audio. Un processus qui disparaît pendant la lecture est ignoré.
    static func read() throws(HALError) -> [AudioProcess] {
        try HALProperty.objectList(HALProperty.systemObject, kAudioHardwarePropertyProcessObjectList).compactMap { object in
            try? process(object)
        }
    }

    /// L'objet processus de `pid`, nil s'il n'a ouvert aucune connexion audio.
    static func processObject(pid: pid_t) throws(HALError) -> AudioObjectID? {
        var address = HALProperty.address(kAudioHardwarePropertyTranslatePIDToProcessObject)
        var qualifier = pid
        var object = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = AudioObjectGetPropertyData(
            HALProperty.systemObject, &address, UInt32(MemoryLayout<pid_t>.size), &qualifier, &size, &object
        )
        guard status == noErr else { throw HALError(status: status) }
        return object == kAudioObjectUnknown ? nil : object
    }

    private static func process(_ object: AudioObjectID) throws(HALError) -> AudioProcess {
        AudioProcess(
            objectID: object,
            pid: try HALProperty.value(object, kAudioProcessPropertyPID, initial: pid_t(0)),
            bundleID: try HALProperty.string(object, kAudioProcessPropertyBundleID).flatMap { $0.isEmpty ? nil : $0 },
            isRunningInput: try HALProperty.flag(object, kAudioProcessPropertyIsRunningInput),
            isRunningOutput: try HALProperty.flag(object, kAudioProcessPropertyIsRunningOutput)
        )
    }
}
