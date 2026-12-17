import AudioToolbox
import CoreAudio
import SouffleCore

/// Une sortie audio du Mac : son identité durable, et les deux réglages dont la coupure a besoin.
struct OutputDevice {
    /// Reste la même quand l'appareil est débranché puis rebranché, contrairement à `id`.
    let uid: String
    /// Change à chaque branchement.
    let id: AudioObjectID

    private static let mute = HALProperty.address(kAudioDevicePropertyMute, kAudioObjectPropertyScopeOutput)
    /// Le volume général, celui des touches du clavier, même quand l'appareil règle chaque canal à part.
    private static let volume = HALProperty.address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioObjectPropertyScopeOutput)

    /// La sortie choisie dans les réglages Son.
    static var current: OutputDevice? {
        (try? HALProperty.value(HALProperty.systemObject, kAudioHardwarePropertyDefaultOutputDevice,
                                initial: AudioObjectID(kAudioObjectUnknown))).flatMap(OutputDevice.init(id:))
    }

    /// nil : l'appareil n'est plus branché.
    static func connected(uid: String) -> OutputDevice? {
        var target = HALProperty.address(kAudioHardwarePropertyTranslateUIDToDevice)
        var id = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var cfUID = uid as CFString
        let status = withUnsafePointer(to: &cfUID) {
            AudioObjectGetPropertyData(HALProperty.systemObject, &target, UInt32(MemoryLayout<CFString>.size), $0, &size, &id)
        }
        return status == noErr ? OutputDevice(id: id) : nil
    }

    private init?(id: AudioObjectID) {
        guard id != kAudioObjectUnknown,
              let uid = try? HALProperty.string(id, kAudioDevicePropertyDeviceUID) else { return nil }
        self.id = id
        self.uid = uid
    }

    /// Seulement ce que l'on peut régler : un réglage en lecture seule compte comme absent.
    var controls: OutputControls {
        OutputControls(isMuted: settable(Self.mute, initial: UInt32(0)).map { $0 != 0 },
                       volume: settable(Self.volume, initial: Float32(0)))
    }

    private func settable<Value: BitwiseCopyable>(_ address: AudioObjectPropertyAddress, initial: Value) -> Value? {
        isSettable(address) ? try? HALProperty.value(id, address, initial: initial) : nil
    }

    /// `handler` est appelé sur `queue` à chaque changement du muet ou du volume, jusqu'au débranchement.
    func onSoundChanged(queue: DispatchQueue, _ handler: @escaping @Sendable () -> Void) {
        for var address in [Self.mute, Self.volume] where isSettable(address) {
            let status = AudioObjectAddPropertyListenerBlock(id, &address, queue) { _, _ in handler() }
            if status != noErr { Log.audio.error("Sound changes not watched: \(status, privacy: .public)") }
        }
    }

    func setMuted(_ isMuted: Bool) -> Bool {
        write(UInt32(isMuted ? 1 : 0), to: Self.mute)
    }

    func setVolume(_ level: Float) -> Bool {
        write(Float32(level), to: Self.volume)
    }

    private func isSettable(_ address: AudioObjectPropertyAddress) -> Bool {
        var address = address
        var settable = DarwinBoolean(false)
        guard AudioObjectHasProperty(id, &address) else { return false }
        return AudioObjectIsPropertySettable(id, &address, &settable) == noErr && settable.boolValue
    }

    private func write<Value: BitwiseCopyable>(_ value: Value, to address: AudioObjectPropertyAddress) -> Bool {
        var address = address
        var value = value
        return AudioObjectSetPropertyData(id, &address, 0, nil, UInt32(MemoryLayout<Value>.size), &value) == noErr
    }
}

/// Les vraies sorties du Mac, pour `OutputMuteKeeper`.
struct SystemOutputs: AudioOutputs {
    func currentUID() -> String? {
        OutputDevice.current?.uid
    }

    func controls(of uid: String) -> OutputControls? {
        OutputDevice.connected(uid: uid)?.controls
    }

    func setMuted(_ isMuted: Bool, on uid: String) -> Bool {
        OutputDevice.connected(uid: uid)?.setMuted(isMuted) ?? false
    }

    func setVolume(_ volume: Float, on uid: String) -> Bool {
        OutputDevice.connected(uid: uid)?.setVolume(volume) ?? false
    }

    /// `handler` est appelé sur `queue` quand une sortie ou une entrée est branchée ou débranchée, pendant toute la vie
    /// de l'app.
    static func onDevicesChanged(queue: DispatchQueue, _ handler: @escaping @Sendable () -> Void) {
        var devices = HALProperty.address(kAudioHardwarePropertyDevices)
        let status = AudioObjectAddPropertyListenerBlock(HALProperty.systemObject, &devices, queue) { _, _ in
            handler()
        }
        if status != noErr { Log.audio.error("Device changes not watched: \(status, privacy: .public)") }
    }
}
