import CoreAudio

/// Tells when the Mac's own volume goes up or down. The web page could only guess it from the keys.
final class Volume {
    var onChange: (_ up: Bool) -> Void = { _ in }
    private var device = AudioObjectID(kAudioObjectUnknown), last: Float?, muted = false
    private lazy var listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.changed() }
    private lazy var moved: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.follow() }
    private static func address(_ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope) -> AudioObjectPropertyAddress { .init(mSelector: s, mScope: scope, mElement: kAudioObjectPropertyElementMain) }
    private var output = address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
    private var level = address(0x766D7663, kAudioObjectPropertyScopeOutput)      // 'vmvc', the slider in the menu bar
    private var mute = address(kAudioDevicePropertyMute, kAudioObjectPropertyScopeOutput)

    init() { AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &output, .main, moved); follow() }

    private func follow() { // the output that is in use now
        if device != kAudioObjectUnknown { AudioObjectRemovePropertyListenerBlock(device, &level, .main, listener); AudioObjectRemovePropertyListenerBlock(device, &mute, .main, listener) }
        var id = AudioObjectID(kAudioObjectUnknown), size = UInt32(MemoryLayout<AudioObjectID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &output, 0, nil, &size, &id)
        device = id; guard id != kAudioObjectUnknown else { last = nil; return }
        AudioObjectAddPropertyListenerBlock(id, &level, .main, listener); AudioObjectAddPropertyListenerBlock(id, &mute, .main, listener)
        (last, muted) = read()
    }
    private func read() -> (Float?, Bool) {
        var v: Float32 = 0, m: UInt32 = 0, a = UInt32(MemoryLayout<Float32>.size), b = UInt32(MemoryLayout<UInt32>.size)
        let ok = AudioObjectGetPropertyData(device, &level, 0, nil, &a, &v) == noErr
        let quiet = AudioObjectGetPropertyData(device, &mute, 0, nil, &b, &m) == noErr && m != 0
        return (ok ? v : nil, quiet)
    }
    private func changed() {
        let (v, m) = read(), was = muted ? 0 : last ?? 0, now = m ? 0 : v ?? 0; (last, muted) = (v, m)
        if abs(now - was) > 0.001 { onChange(now > was) }
    }
}
