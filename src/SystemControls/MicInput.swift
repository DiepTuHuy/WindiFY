import CoreAudio
import Foundation

/// Tắt/bật mic hệ thống qua CoreAudio (thiết bị thu mặc định). Mic built-in của MacBook cho ghi thuộc tính mute (đã đo trên máy này);
/// thiết bị nào không có mute thì dùng âm lượng thu về 0 và nhớ mức cũ để trả lại.
enum MicInput {
    private static func address(_ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioDevicePropertyScopeInput) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    static func defaultInputDevice() -> AudioDeviceID? {
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var a = address(kAudioHardwarePropertyDefaultInputDevice, scope: kAudioObjectPropertyScopeGlobal)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &id) == noErr, id != 0 else { return nil }
        return id
    }

    private static func settable(_ dev: AudioDeviceID, _ sel: AudioObjectPropertySelector) -> Bool {
        var a = address(sel)
        var s = DarwinBoolean(false)
        return AudioObjectHasProperty(dev, &a) && AudioObjectIsPropertySettable(dev, &a, &s) == noErr && s.boolValue
    }

    /// Có chỉnh được mic không (có mute hoặc âm lượng thu).
    static var canControl: Bool {
        guard let dev = defaultInputDevice() else { return false }
        return settable(dev, kAudioDevicePropertyMute) || settable(dev, kAudioDevicePropertyVolumeScalar)
    }

    private static func getMute(_ dev: AudioDeviceID) -> Bool? {
        var a = address(kAudioDevicePropertyMute)
        guard AudioObjectHasProperty(dev, &a) else { return nil }
        var m = UInt32(0), size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(dev, &a, 0, nil, &size, &m) == noErr ? m != 0 : nil
    }

    private static func getVolume(_ dev: AudioDeviceID) -> Float? {
        var a = address(kAudioDevicePropertyVolumeScalar)
        guard AudioObjectHasProperty(dev, &a) else { return nil }
        var v = Float32(0), size = UInt32(MemoryLayout<Float32>.size)
        return AudioObjectGetPropertyData(dev, &a, 0, nil, &size, &v) == noErr ? v : nil
    }

    private static func setVolume(_ dev: AudioDeviceID, _ value: Float) -> Bool {
        var a = address(kAudioDevicePropertyVolumeScalar)
        var v = Float32(value)
        return AudioObjectSetPropertyData(dev, &a, 0, nil, UInt32(MemoryLayout<Float32>.size), &v) == noErr
    }

    /// Mức thu trước khi tắt (chỉ dùng cho thiết bị không có mute), theo thiết bị.
    nonisolated(unsafe) private static var savedVolume: [AudioDeviceID: Float] = [:]

    /// nil nếu không đọc được (không có thiết bị thu / không hỗ trợ).
    static func isMuted() -> Bool? {
        guard let dev = defaultInputDevice() else { return nil }
        if let m = getMute(dev) { return m }
        if let v = getVolume(dev) { return v <= 0.001 }
        return nil
    }

    @discardableResult
    static func setMuted(_ muted: Bool) -> Bool {
        guard let dev = defaultInputDevice() else { return false }
        if settable(dev, kAudioDevicePropertyMute) {
            var a = address(kAudioDevicePropertyMute)
            var m = UInt32(muted ? 1 : 0)
            return AudioObjectSetPropertyData(dev, &a, 0, nil, UInt32(MemoryLayout<UInt32>.size), &m) == noErr
        }
        guard settable(dev, kAudioDevicePropertyVolumeScalar), let current = getVolume(dev) else { return false }
        if muted {
            if current > 0.001 { savedVolume[dev] = current }
            return setVolume(dev, 0)
        }
        return setVolume(dev, savedVolume[dev] ?? 0.75)
    }

    /// Lắng nghe mic bị tắt/bật từ nguồn khác (phím tắt, app họp...) và đổi thiết bị thu. `onChange` gọi trên main queue.
    final class Listener {
        private var device: AudioDeviceID = 0
        private let onChange: () -> Void
        private var deviceBlock: AudioObjectPropertyListenerBlock?
        private var propBlock: AudioObjectPropertyListenerBlock?
        private static let selectors: [AudioObjectPropertySelector] = [kAudioDevicePropertyMute, kAudioDevicePropertyVolumeScalar]

        init(onChange: @escaping () -> Void) {
            self.onChange = onChange
            attach()
            var a = MicInput.address(kAudioHardwarePropertyDefaultInputDevice, scope: kAudioObjectPropertyScopeGlobal)
            let b: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.detach(); self?.attach(); self?.onChange() }
            deviceBlock = b
            AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &a, .main, b)
        }

        private func attach() {
            guard let dev = MicInput.defaultInputDevice() else { return }
            device = dev
            let b: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.onChange() }
            propBlock = b
            for sel in Self.selectors {
                var a = MicInput.address(sel)
                if AudioObjectHasProperty(dev, &a) { AudioObjectAddPropertyListenerBlock(dev, &a, .main, b) }
            }
        }

        private func detach() {
            guard device != 0, let b = propBlock else { return }
            for sel in Self.selectors {
                var a = MicInput.address(sel)
                AudioObjectRemovePropertyListenerBlock(device, &a, .main, b)
            }
            device = 0
        }

        deinit {
            detach()
            if let b = deviceBlock {
                var a = MicInput.address(kAudioHardwarePropertyDefaultInputDevice, scope: kAudioObjectPropertyScopeGlobal)
                AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &a, .main, b)
            }
        }
    }
}
