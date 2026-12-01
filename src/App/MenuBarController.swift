import AppKit

/// Biểu tượng trên menu bar: cài đặt, thử đảo, thoát.
@MainActor
final class MenuBarController: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let model: IslandModel
    private let openSettings: () -> Void
    private let clearClipboard: () -> Void
    private let clearShelf: () -> Void
    private let toggleLockPreview: () -> Void
    private let restoreNotificationCenter: () -> Void
    private let notificationsStatus = NSMenuItem()
    var isNotificationsTrusted: () -> Bool = { AccessibilityPermission.isTrusted }
    /// Lối thoát phụ: mục "Mở khóa bàn phím" chỉ hiện khi đang khóa (chuột luôn dùng được).
    var isKeyboardLocked: () -> Bool = { false }
    var unlockKeyboard: () -> Void = {}
    private let unlockItem = NSMenuItem(title: "Mở khóa bàn phím", action: nil, keyEquivalent: "")

    init(model: IslandModel, openSettings: @escaping () -> Void, clearClipboard: @escaping () -> Void, clearShelf: @escaping () -> Void, restoreNotificationCenter: @escaping () -> Void, toggleLockPreview: @escaping () -> Void) {
        self.model = model
        self.openSettings = openSettings
        self.clearClipboard = clearClipboard
        self.clearShelf = clearShelf
        self.toggleLockPreview = toggleLockPreview
        self.restoreNotificationCenter = restoreNotificationCenter
        super.init()
        item.button?.image = Self.menuBarIcon()
        let menu = NSMenu()
        let stamp = menu.addItem(withTitle: "Build: \(Self.buildStamp)", action: nil, keyEquivalent: "")
        stamp.isEnabled = false
        notificationsStatus.target = self
        notificationsStatus.action = #selector(grantAccessibility)
        menu.addItem(notificationsStatus)
        unlockItem.target = self; unlockItem.action = #selector(unlockKeys); unlockItem.isHidden = true
        menu.addItem(unlockItem)
        menu.delegate = self
        refreshNotificationsStatus()
        menu.addItem(.separator())
        menu.addItem(withTitle: "Mở rộng đảo", action: #selector(expand), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Thử peek demo", action: #selector(demoPeek), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Xóa lịch sử clipboard (giữ mục ghim)", action: #selector(clear), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Dọn shelf (không xóa file thật)", action: #selector(clearShelfItems), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Khôi phục Notification Center (nếu banner biến mất)", action: #selector(restoreNC), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Xem thử màn hình khóa (bật/tắt)", action: #selector(lockPreview), keyEquivalent: "").target = self
        menu.addItem(.separator())
        let settings = menu.addItem(withTitle: "Cài đặt…", action: #selector(settings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Thoát Windify", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
    }

    /// Icon menu bar: viên thuốc đơn sắc theo logo (src/Resources/MenuBarIcon.png + @2x, 18x11pt). Là ảnh "template" nên macOS tự đổi màu theo
    /// giao diện sáng/tối và khi bấm. Thiếu file thì dùng SF Symbol cũ.
    static func menuBarIcon() -> NSImage? {
        if let img = NSImage(named: "MenuBarIcon") {
            img.isTemplate = true
            img.size = NSSize(width: 18, height: 11)
            img.accessibilityDescription = "Windify"
            return img
        }
        return NSImage(systemSymbolName: "capsule.fill", accessibilityDescription: "Windify")
    }

    /// Giờ build của file thực thi đang chạy, để biết chắc mình đang xem đúng bản mới.
    private static var buildStamp: String {
        let url = Bundle.main.executableURL ?? Bundle.main.bundleURL
        let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .now
        return date.formatted(.dateTime.day().month().hour().minute().second())
    }

    @objc private func expand() { model.expand() }
    @objc private func demoPeek() {
        model.present(DemoActivity(title: "Xin chào từ Windify", detail: "Đây là activity demo của M1"))
    }
    @objc private func clear() { clearClipboard() }
    @objc private func clearShelfItems() { clearShelf() }
    func menuWillOpen(_ menu: NSMenu) { refreshNotificationsStatus(); unlockItem.isHidden = !isKeyboardLocked() }
    @objc private func unlockKeys() { unlockKeyboard() }

    private func refreshNotificationsStatus() {
        if isNotificationsTrusted() {
            notificationsStatus.title = "Thông báo: đang hoạt động"
            notificationsStatus.isEnabled = false
        } else {
            notificationsStatus.title = "⚠︎ Thông báo: CHƯA có quyền Trợ năng, bấm để cấp"
            notificationsStatus.isEnabled = true
        }
    }

    @objc private func grantAccessibility() { AccessibilityPermission.requestPrompt() }
    @objc private func restoreNC() { restoreNotificationCenter() }
    @objc private func lockPreview() { toggleLockPreview() }
    @objc private func settings() { openSettings() }
}
