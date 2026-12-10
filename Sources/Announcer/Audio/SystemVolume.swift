import AudioToolbox
import CoreAudio
import Foundation

/// The default output device's volume and mute, through CoreAudio.
/// Some outputs (HDMI, many USB interfaces) have no software volume; then every call does nothing.
enum SystemVolume {
    struct Saved: Equatable {
        var device: AudioDeviceID
        var volume: Float32?
        var muted: Bool?
        /// What raise set, so restore leaves alone a volume someone changed meanwhile.
        var raisedTo: Float32?
    }

    static func defaultOutput() -> AudioDeviceID? {
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id)
        return status == noErr && id != kAudioObjectUnknown ? id : nil
    }

    private static func volumeAddress() -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                                   mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    }

    private static func muteAddress() -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute, mScope: kAudioDevicePropertyScopeOutput,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    static func volume(_ device: AudioDeviceID) -> Float32? {
        var address = volumeAddress()
        guard AudioObjectHasProperty(device, &address) else { return nil }
        var value = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    static func muted(_ device: AudioDeviceID) -> Bool? {
        var address = muteAddress()
        guard AudioObjectHasProperty(device, &address) else { return nil }
        var value = UInt32(0)
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr ? value != 0 : nil
    }

    @discardableResult
    static func setVolume(_ device: AudioDeviceID, _ value: Float32) -> Bool {
        var address = volumeAddress()
        var settable = DarwinBoolean(false)
        guard AudioObjectHasProperty(device, &address),
              AudioObjectIsPropertySettable(device, &address, &settable) == noErr, settable.boolValue else { return false }
        var v = min(1, max(0, value))
        return AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<Float32>.size), &v) == noErr
    }

    @discardableResult
    static func setMuted(_ device: AudioDeviceID, _ on: Bool) -> Bool {
        var address = muteAddress()
        var settable = DarwinBoolean(false)
        guard AudioObjectHasProperty(device, &address),
              AudioObjectIsPropertySettable(device, &address, &settable) == noErr, settable.boolValue else { return false }
        var v: UInt32 = on ? 1 : 0
        return AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &v) == noErr
    }

    /// Unmutes and raises the volume to at least `percent`. Returns what to put back, or nil if nothing changed.
    static func raise(to percent: Int) -> Saved? {
        guard let device = defaultOutput() else { return nil }
        let target = Float32(min(100, max(0, percent))) / 100
        var saved = Saved(device: device)
        if muted(device) == true, setMuted(device, false) { saved.muted = true }
        if let now = volume(device), now + 0.005 < target, setVolume(device, target) {
            saved.volume = now
            saved.raisedTo = volume(device) ?? target
        }
        guard saved.muted != nil || saved.volume != nil else { return nil }
        Log.info(.audio, "volume raised to \(percent)%" + (saved.muted == true ? ", unmuted" : ""))
        return saved
    }

    /// Puts back what raise changed, on the same device, if it's still there.
    static func restore(_ saved: Saved) {
        if let v = saved.volume {
            if let set = saved.raisedTo, let now = volume(saved.device), abs(now - set) > 0.02 {
                Log.info(.audio, "volume changed while a message played; left as it is")
            } else {
                setVolume(saved.device, v)
            }
        }
        if saved.muted == true { setMuted(saved.device, true) }
        Log.info(.audio, "volume put back")
    }
}
