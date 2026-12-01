import AppKit
import CoreGraphics

/// Khóa bàn phím để lau phím: nuốt mọi sự kiện bàn phím (phím thường, phím bổ trợ, phím media/F-key) bằng event tap ở mức phiên đăng nhập.
/// Chuột / trackpad không bị đụng nên luôn mở khóa được bằng cách bấm lại ô "Khóa bàn phím". Cần quyền Trợ năng.
/// Event tap CHỈ tồn tại trong lúc đang khóa (không khóa thì không có gì chặn phím của bạn).
/// Không chặn được: nút nguồn / Touch ID và vài tổ hợp phím do chính macOS xử lý trước khi tới event tap.
final class KeyboardLock {
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private(set) var swallowed = 0

    var isLocked: Bool { tap != nil }

    /// Bật khóa. false nếu không tạo được event tap (thiếu quyền Trợ năng).
    @discardableResult
    func lock() -> Bool {
        guard tap == nil else { return true }
        // keyDown(10) keyUp(11) flagsChanged(12) NX_SYSDEFINED(14: phím media, độ sáng, âm lượng...)
        let mask = CGEventMask((1 << 10) | (1 << 11) | (1 << 12) | (1 << 14))
        let cb: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let me = Unmanaged<KeyboardLock>.fromOpaque(refcon).takeUnretainedValue()
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let t = me.tap { CGEvent.tapEnable(tap: t, enable: true) }   // hệ thống tắt tap thì bật lại, không để lộ phím
                return Unmanaged.passUnretained(event)
            }
            me.swallowed += 1
            return nil
        }
        guard let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                        eventsOfInterest: mask, callback: cb, userInfo: Unmanaged.passUnretained(self).toOpaque()) else {
            Debug.log("khóa bàn phím: không tạo được event tap (thiếu quyền Trợ năng?)")
            return false
        }
        tap = t
        let src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, t, 0)
        source = src
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)
        swallowed = 0
        Debug.log("khóa bàn phím: BẬT")
        return true
    }

    func unlock() {
        guard let t = tap else { return }
        CGEvent.tapEnable(tap: t, enable: false)
        if let src = source { CFRunLoopRemoveSource(CFRunLoopGetMain(), src, .commonModes) }
        CFMachPortInvalidate(t)
        tap = nil; source = nil
        Debug.log("khóa bàn phím: tắt (đã nuốt \(swallowed) sự kiện)")
    }

    deinit { unlock() }
}

/// Cách bật/tắt khóa (tách ra để test không khóa bàn phím thật).
struct KeyboardLockBackend {
    var lock: () -> Bool
    var unlock: () -> Void
    static func system() -> KeyboardLockBackend {
        let k = KeyboardLock()
        return KeyboardLockBackend(lock: { k.lock() }, unlock: { k.unlock() })
    }
}
