import AppKit
import CoreGraphics

enum MediaKey: Int {
    case volumeUp = 0, volumeDown = 1, brightnessUp = 2, brightnessDown = 3, mute = 7
}

/// Bước điều chỉnh giống macOS: 1/16, giữ Shift+Option thì 1/64. Làm tròn về lưới bước.
enum LevelStep {
    static func next(current: Float, up: Bool, fine: Bool) -> Float {
        let step: Float = fine ? 1.0 / 64 : 1.0 / 16
        let x = current / step
        let n = up ? floor(x + 0.001) + 1 : ceil(x - 0.001) - 1
        return min(max(n * step, 0), 1)
    }
}

/// Chặn các phím âm lượng / độ sáng / tắt tiếng (NX_SYSDEFINED) để tự xử lý, nhờ vậy HUD gốc của macOS không hiện.
/// Cần quyền Accessibility. `handler` trả true = đã xử lý, nuốt phím; false = để hệ thống xử lý như thường.
final class MediaKeyTap {
    typealias Handler = (_ key: MediaKey, _ isDown: Bool, _ fine: Bool) -> Bool
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private let handler: Handler

    init(handler: @escaping Handler) { self.handler = handler }

    var isRunning: Bool { tap != nil }

    @discardableResult
    func start() -> Bool {
        guard tap == nil else { return true }
        let mask = CGEventMask(1 << 14)   // NX_SYSDEFINED
        let cb: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let me = Unmanaged<MediaKeyTap>.fromOpaque(refcon).takeUnretainedValue()
            return me.handle(type: type, event: event)
        }
        guard let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                        eventsOfInterest: mask, callback: cb, userInfo: Unmanaged.passUnretained(self).toOpaque()) else {
            Debug.log("phím media: không tạo được event tap (thiếu quyền Trợ năng?)")
            return false
        }
        tap = t
        let src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, t, 0)
        source = src
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)
        Debug.log("phím media: đã bật event tap")
        return true
    }

    func stop() {
        if let src = source { CFRunLoopRemoveSource(CFRunLoopGetMain(), src, .commonModes) }
        if let t = tap { CGEvent.tapEnable(tap: t, enable: false) }
        tap = nil; source = nil
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let t = tap { CGEvent.tapEnable(tap: t, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        guard type.rawValue == 14, let ns = NSEvent(cgEvent: event), ns.subtype.rawValue == 8 else { return Unmanaged.passUnretained(event) }
        let data1 = ns.data1
        let code = (data1 & 0xFFFF0000) >> 16
        let flags = data1 & 0x0000FFFF
        let isDown = ((flags & 0xFF00) >> 8) == 0xA
        guard let key = MediaKey(rawValue: code) else { return Unmanaged.passUnretained(event) }
        let mods = ns.modifierFlags
        let fine = mods.contains(.shift) && mods.contains(.option)
        let consumed = MainActor.assumeIsolated { handler(key, isDown, fine) }
        return consumed ? nil : Unmanaged.passUnretained(event)
    }
}
