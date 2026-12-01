import AppKit

/// Cầu nối tới SkyLight (private) để đưa cửa sổ lên màn hình khóa. Đã kiểm chứng ở spike S2:
/// space mức tuyệt đối 400 (`NotificationCenterAtScreenLock`; Int32.max thì KHÔNG hiện),
/// cửa sổ phải đặt `canBecomeVisibleWithoutLogin = true` và level `Int32.max - 2`.
@MainActor
final class SkyLightSpace {
    static let shared = SkyLightSpace()

    private typealias MainConn = @convention(c) () -> Int32
    private typealias SpaceCreate = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias SetLevel = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias ShowSpaces = @convention(c) (Int32, CFArray) -> Int32
    private typealias AddWindows = @convention(c) (Int32, Int32, CFArray, Int32) -> Int32

    private var connection: Int32 = 0
    private var space: Int32 = 0
    private var addWindows: AddWindows?
    private(set) var isAvailable = false

    static let windowLevel = NSWindow.Level(rawValue: Int(Int32.max - 2))

    private init() {
        guard let h = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW),
              let a = dlsym(h, "SLSMainConnectionID"), let b = dlsym(h, "SLSSpaceCreate"),
              let c = dlsym(h, "SLSSpaceSetAbsoluteLevel"), let d = dlsym(h, "SLSShowSpaces"),
              let e = dlsym(h, "SLSSpaceAddWindowsAndRemoveFromSpaces") else {
            Debug.log("khóa màn hình: không resolve được SkyLight")
            return
        }
        let mainConn = unsafeBitCast(a, to: MainConn.self)
        let create = unsafeBitCast(b, to: SpaceCreate.self)
        let setLevel = unsafeBitCast(c, to: SetLevel.self)
        let show = unsafeBitCast(d, to: ShowSpaces.self)
        addWindows = unsafeBitCast(e, to: AddWindows.self)
        connection = mainConn()
        space = create(connection, 1, 0)
        let level = Int32(ProcessInfo.processInfo.environment["WINDIFY_LOCK_LEVEL"] ?? "400") ?? 400
        let r1 = setLevel(connection, space, level)
        let r2 = show(connection, [space] as CFArray)
        isAvailable = true
        Debug.log("khóa màn hình: SkyLight cid=\(connection) space=\(space) level=\(level) setLevel=\(r1) show=\(r2)")
    }

    /// Đưa các cửa sổ (đã có windowNumber) vào space mức cao.
    func attach(_ windows: [NSWindow]) {
        guard isAvailable, let addWindows else { return }
        let ids = windows.map { Int32($0.windowNumber) }
        let r = addWindows(connection, space, ids as CFArray, 7)
        Debug.log("khóa màn hình: thêm cửa sổ \(ids) vào space → \(r)")
    }
}
