import CoreAudio
import Foundation
import os

/// Un appel au serveur audio (HAL) qui a échoué, avec son code.
struct HALError: Error {
    let status: OSStatus
}

/// Lectures de propriétés du serveur audio (HAL). Appels bloquants, parfois longs (T11) :
/// jamais sur le thread principal.
enum HALProperty {
    static let systemObject = AudioObjectID(kAudioObjectSystemObject)

    static func address(_ selector: AudioObjectPropertySelector,
                        _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    /// Une valeur de taille fixe (identifiant, booléen UInt32, format…).
    static func value<T: BitwiseCopyable>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, initial: T) throws(HALError) -> T {
        try value(object, address(selector), initial: initial)
    }

    static func value<T: BitwiseCopyable>(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress, initial: T) throws(HALError) -> T {
        var address = address
        var value = initial
        var size = UInt32(MemoryLayout<T>.size)
        let status = withUnsafeMutablePointer(to: &value) { pointer in
            AudioObjectGetPropertyData(object, &address, 0, nil, &size, pointer)
        }
        guard status == noErr else { throw HALError(status: status) }
        return value
    }

    static func flag(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) throws(HALError) -> Bool {
        try value(object, selector, initial: UInt32(0)) != 0
    }

    static func string(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) throws(HALError) -> String? {
        var address = address(selector)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = withUnsafeMutablePointer(to: &value) { pointer in
            AudioObjectGetPropertyData(object, &address, 0, nil, &size, pointer)
        }
        guard status == noErr else { throw HALError(status: status) }
        return value?.takeRetainedValue() as String?
    }

    static func objectList(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) throws(HALError) -> [AudioObjectID] {
        var address = address(selector)
        var size: UInt32 = 0
        var status = AudioObjectGetPropertyDataSize(object, &address, 0, nil, &size)
        guard status == noErr else { throw HALError(status: status) }
        var objects = [AudioObjectID](repeating: AudioObjectID(kAudioObjectUnknown), count: Int(size) / MemoryLayout<AudioObjectID>.size)
        status = AudioObjectGetPropertyData(object, &address, 0, nil, &size, &objects)
        guard status == noErr else { throw HALError(status: status) }
        return Array(objects.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }
}

/// Une lecture du HAL à la fois, sur sa propre file, dans un budget de temps. Si le serveur audio ne répond pas
/// (T11), l'appelant repart avec `nil` et les lectures suivantes aussi, sans s'empiler derrière celle qui traîne ni
/// occuper les threads de Swift Concurrency.
final class HALReader: Sendable {
    private let queue: DispatchQueue
    private let busy = OSAllocatedUnfairLock(initialState: false)

    init(label: String) {
        queue = DispatchQueue(label: label)
    }

    func read<T: Sendable>(budget: DispatchTimeInterval, _ work: @escaping @Sendable () -> T?) async -> T? {
        let free = busy.withLock { busy in
            defer { busy = true }
            return !busy
        }
        guard free else { return nil }
        return await withCheckedContinuation { continuation in
            let resumed = OSAllocatedUnfairLock(initialState: false)
            let finish: @Sendable (T?) -> Void = { value in
                let first = resumed.withLock { done in
                    defer { done = true }
                    return !done
                }
                if first { continuation.resume(returning: value) }
            }
            queue.async { [busy] in
                let value = work()
                busy.withLock { $0 = false }
                finish(value)
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + budget) { finish(nil) }
        }
    }
}
