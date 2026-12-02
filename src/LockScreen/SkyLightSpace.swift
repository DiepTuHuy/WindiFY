import AppKit

/// Cầu nối tới SkyLight (private) để đưa cửa sổ lên màn hình khóa. Đã kiểm chứng ở spike S2:
/// space mức tuyệt đối 400 (`NotificationCenterAtScreenLock`; Int32.max thì KHÔNG hiện),
/// cửa sổ phải đặt `canBecomeVisibleWithoutLogin = true` và level `Int32.max - 2`.
@MainActor
final class SkyLightSpace {
    static let shared = SkyLightSpace(level: Int32(ProcessInfo.processInfo.environment["WINDIFY_LOCK_LEVEL"] ?? "400") ?? 400, label: "khóa màn hình")
    /// Space riêng cho panel đảo: giữ đảo hiện cả khi vào Mission Control (cửa sổ thường bị ẩn ở đó). Tách khỏi space của lockscreen để hai bên không ảnh hưởng nhau.
    /// `WINDIFY_NO_ISLAND_SPACE=1` tắt (về cách cũ: cửa sổ thường của app).
    static let island = SkyLightSpace(level: 400, label: "đảo", enabled: ProcessInfo.processInfo.environment["WINDIFY_NO_ISLAND_SPACE"] == nil)

    private typealias MainConn = @convention(c) () -> Int32
    private typealias SpaceCreate = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias SetLevel = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias ShowSpaces = @convention(c) (Int32, CFArray) -> Int32
    private typealias AddWindows = @convention(c) (Int32, Int32, CFArray, Int32) -> Int32

    private let label: String
    private var connection: Int32 = 0
    private var space: Int32 = 0
    private var addWindows: AddWindows?
    private(set) var isAvailable = false

    static let windowLevel = NSWindow.Level(rawValue: Int(Int32.max - 2))

    private init(level: Int32, label: String, enabled: Bool = true) {
        self.label = label
        guard enabled, let h = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW),
              let a = dlsym(h, "SLSMainConnectionID"), let b = dlsym(h, "SLSSpaceCreate"),
              let c = dlsym(h, "SLSSpaceSetAbsoluteLevel"), let d = dlsym(h, "SLSShowSpaces"),
              let e = dlsym(h, "SLSSpaceAddWindowsAndRemoveFromSpaces") else {
            Debug.log("\(label): không dùng được SkyLight")
            return
        }
        let mainConn = unsafeBitCast(a, to: MainConn.self)
        let create = unsafeBitCast(b, to: SpaceCreate.self)
        let setLevel = unsafeBitCast(c, to: SetLevel.self)
        let show = unsafeBitCast(d, to: ShowSpaces.self)
        addWindows = unsafeBitCast(e, to: AddWindows.self)
        connection = mainConn()
        space = create(connection, 1, 0)
        let r1 = setLevel(connection, space, level)
        let r2 = show(connection, [space] as CFArray)
        isAvailable = true
        Debug.log("\(label): SkyLight cid=\(connection) space=\(space) level=\(level) setLevel=\(r1) show=\(r2)")
    }

    /// Đưa các cửa sổ (đã có windowNumber) vào space mức cao.
    func attach(_ windows: [NSWindow]) {
        guard isAvailable, let addWindows else { return }
        let ids = windows.map { Int32($0.windowNumber) }.filter { $0 > 0 }
        guard !ids.isEmpty else { return }
        let r = addWindows(connection, space, ids as CFArray, 7)
        Debug.log("\(label): thêm cửa sổ \(ids) vào space → \(r)")
    }
}
