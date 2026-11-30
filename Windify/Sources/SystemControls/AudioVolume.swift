import CoreAudio
import Foundation

/// Âm lượng hệ thống qua CoreAudio (thiết bị phát mặc định). Dùng "virtual main volume" như thanh trượt của macOS.
enum AudioVolume {
    private static let virtualMainVolume: AudioObjectPropertySelector = 0x766D7663   // 'vmvc'

    private static func address(_ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioDevicePropertyScopeOutput,
                                element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
    }

    static func defaultOutputDevice() -> AudioDeviceID? {
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var a = address(kAudioHardwarePropertyDefaultOutputDevice, scope: kAudioObjectPropertyScopeGlobal)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &id) == noErr, id != 0 else { return nil }
        return id
    }

    /// 0...1, nil nếu thiết bị không cho chỉnh âm lượng bằng phần mềm (vd. một số HDMI).
    static func volume() -> Float? {
        guard let dev = defaultOutputDevice() else { return nil }
        var a = address(virtualMainVolume)
        guard AudioObjectHasProperty(dev, &a) else { return nil }
        var v = Float32(0), size = UInt32(MemoryLayout<Float32>.size)
        return AudioObjectGetPropertyData(dev, &a, 0, nil, &size, &v) == noErr ? v : nil
    }

    static var canSetVolume: Bool {
        guard let dev = defaultOutputDevice() else { return false }
        var a = address(virtualMainVolume)
        var settable = DarwinBoolean(false)
        return AudioObjectHasProperty(dev, &a) && AudioObjectIsPropertySettable(dev, &a, &settable) == noErr && settable.boolValue
    }

    @discardableResult
    static func setVolume(_ value: Float) -> Bool {
        guard let dev = defaultOutputDevice() else { return false }
        var a = address(virtualMainVolume)
        var v = Float32(min(max(value, 0), 1))
        return AudioObjectSetPropertyData(dev, &a, 0, nil, UInt32(MemoryLayout<Float32>.size), &v) == noErr
    }

    static func isMuted() -> Bool? {
        guard let dev = defaultOutputDevice() else { return nil }
        var a = address(kAudioDevicePropertyMute)
        guard AudioObjectHasProperty(dev, &a) else { return nil }
        var m = UInt32(0), size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(dev, &a, 0, nil, &size, &m) == noErr ? m != 0 : nil
    }

    static var canMute: Bool {
        guard let dev = defaultOutputDevice() else { return false }
        var a = address(kAudioDevicePropertyMute)
        var settable = DarwinBoolean(false)
        return AudioObjectHasProperty(dev, &a) && AudioObjectIsPropertySettable(dev, &a, &settable) == noErr && settable.boolValue
    }

    @discardableResult
    static func setMuted(_ muted: Bool) -> Bool {
        guard let dev = defaultOutputDevice() else { return false }
        var a = address(kAudioDevicePropertyMute)
        var m = UInt32(muted ? 1 : 0)
        return AudioObjectSetPropertyData(dev, &a, 0, nil, UInt32(MemoryLayout<UInt32>.size), &m) == noErr
    }

    /// Lắng nghe đổi âm lượng/tắt tiếng (từ bất kỳ nguồn nào) và đổi thiết bị phát. `onChange` gọi trên main queue.
    final class Listener {
        private var device: AudioDeviceID = 0
        private let onChange: () -> Void
        private var deviceBlock: AudioObjectPropertyListenerBlock?
        private var propBlock: AudioObjectPropertyListenerBlock?

        init(onChange: @escaping () -> Void) {
            self.onChange = onChange
            attach()
            var a = AudioVolume.address(kAudioHardwarePropertyDefaultOutputDevice, scope: kAudioObjectPropertyScopeGlobal)
            let b: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.reattach(); self?.onChange() }
            deviceBlock = b
            AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &a, .main, b)
        }

        private func attach() {
            guard let dev = AudioVolume.defaultOutputDevice() else { return }
            device = dev
            let b: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.onChange() }
            propBlock = b
            for sel in [AudioVolume.virtualMainVolume, kAudioDevicePropertyMute] {
                var a = AudioVolume.address(sel)
                if AudioObjectHasProperty(dev, &a) { AudioObjectAddPropertyListenerBlock(dev, &a, .main, b) }
            }
        }

        private func detach() {
            guard device != 0, let b = propBlock else { return }
            for sel in [AudioVolume.virtualMainVolume, kAudioDevicePropertyMute] {
                var a = AudioVolume.address(sel)
                AudioObjectRemovePropertyListenerBlock(device, &a, .main, b)
            }
            device = 0
        }

        private func reattach() { detach(); attach() }

        deinit {
            detach()
            if let b = deviceBlock {
                var a = AudioVolume.address(kAudioHardwarePropertyDefaultOutputDevice, scope: kAudioObjectPropertyScopeGlobal)
                AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &a, .main, b)
            }
        }
    }
}
