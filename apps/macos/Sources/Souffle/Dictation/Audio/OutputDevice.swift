import AudioToolbox
import CoreAudio
import SouffleCore

/// Une sortie audio du Mac : son identité durable, et les deux réglages dont la coupure a besoin.
struct OutputDevice {
    /// Reste la même quand l'appareil est débranché puis rebranché, contrairement à `id`.
    let uid: String
    private let id: AudioObjectID

    private static let system = AudioObjectID(kAudioObjectSystemObject)
    private static let mute = address(kAudioDevicePropertyMute, kAudioObjectPropertyScopeOutput)
    /// Le volume général, celui des touches du clavier, même quand l'appareil règle chaque canal à part.
    private static let volume = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioObjectPropertyScopeOutput)

    /// La sortie choisie dans les réglages Son.
    static var current: OutputDevice? {
        var id = AudioObjectID(kAudioObjectUnknown)
        guard read(address(kAudioHardwarePropertyDefaultOutputDevice), of: system, into: &id) else { return nil }
        return OutputDevice(id: id)
    }

    /// nil : l'appareil n'est plus branché.
    static func connected(uid: String) -> OutputDevice? {
        var target = address(kAudioHardwarePropertyTranslateUIDToDevice)
        var id = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var cfUID = uid as CFString
        let status = withUnsafePointer(to: &cfUID) {
            AudioObjectGetPropertyData(system, &target, UInt32(MemoryLayout<CFString>.size), $0, &size, &id)
        }
        return status == noErr ? OutputDevice(id: id) : nil
    }

    private init?(id: AudioObjectID) {
        guard id != kAudioObjectUnknown else { return nil }
        var uid: Unmanaged<CFString>?
        guard Self.read(Self.address(kAudioDevicePropertyDeviceUID), of: id, into: &uid), let uid else { return nil }
        self.id = id
        self.uid = uid.takeRetainedValue() as String
    }

    /// Seulement ce que l'on peut régler : un réglage en lecture seule compte comme absent.
    var controls: OutputControls {
        var muted: UInt32 = 0
        var level: Float32 = 0
        return OutputControls(
            isMuted: isSettable(Self.mute) && Self.read(Self.mute, of: id, into: &muted) ? muted != 0 : nil,
            volume: isSettable(Self.volume) && Self.read(Self.volume, of: id, into: &level) ? level : nil
        )
    }

    func setMuted(_ isMuted: Bool) -> Bool {
        write(UInt32(isMuted ? 1 : 0), to: Self.mute)
    }

    func setVolume(_ level: Float) -> Bool {
        write(Float32(level), to: Self.volume)
    }

    private static func address(_ selector: AudioObjectPropertySelector,
                                _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func read<Value: BitwiseCopyable>(_ address: AudioObjectPropertyAddress, of object: AudioObjectID, into value: inout Value) -> Bool {
        var address = address
        var size = UInt32(MemoryLayout<Value>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr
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
        var devices = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        let status = AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &devices, queue) { _, _ in
            handler()
        }
        if status != noErr { Log.audio.error("Device changes not watched: \(status, privacy: .public)") }
    }
}
