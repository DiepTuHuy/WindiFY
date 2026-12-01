import CoreGraphics
import Foundation

/// Độ sáng màn hình built-in qua DisplayServices (private, chỉ dùng cá nhân).
enum Brightness {
    private typealias GetFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetFn = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private static let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
    private static let getFn: GetFn? = handle.flatMap { dlsym($0, "DisplayServicesGetBrightness") }.map { unsafeBitCast($0, to: GetFn.self) }
    private static let setFn: SetFn? = handle.flatMap { dlsym($0, "DisplayServicesSetBrightness") }.map { unsafeBitCast($0, to: SetFn.self) }

    static var isAvailable: Bool { getFn != nil && setFn != nil && builtInDisplay() != nil }

    /// Màn hình built-in đang bật (nil khi gập máy dùng màn ngoài).
    static func builtInDisplay() -> CGDirectDisplayID? {
        var ids = [CGDirectDisplayID](repeating: 0, count: 8)
        var n: UInt32 = 0
        guard CGGetActiveDisplayList(8, &ids, &n) == .success else { return nil }
        return ids.prefix(Int(n)).first { CGDisplayIsBuiltin($0) != 0 }
    }

    static func get() -> Float? {
        guard let getFn, let d = builtInDisplay() else { return nil }
        var v: Float = 0
        return getFn(d, &v) == 0 ? v : nil
    }

    @discardableResult
    static func set(_ value: Float) -> Bool {
        guard let setFn, let d = builtInDisplay() else { return false }
        return setFn(d, min(max(value, 0), 1)) == 0
    }
}
