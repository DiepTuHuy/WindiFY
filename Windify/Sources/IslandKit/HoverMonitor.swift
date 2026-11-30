import AppKit

/// Theo dõi con trỏ toàn hệ thống (không cần quyền đặc biệt) và báo "trong/ngoài vùng đảo".
@MainActor
final class HoverMonitor {
    private var global: Any?
    private var local: Any?
    private let rect: () -> CGRect?
    private let onChange: (Bool) -> Void

    init(rect: @escaping () -> CGRect?, onChange: @escaping (Bool) -> Void) {
        self.rect = rect
        self.onChange = onChange
    }

    func start() {
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged]
        global = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] _ in
            MainActor.assumeIsolated { self?.evaluate() }
        }
        local = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            MainActor.assumeIsolated { self?.evaluate() }
            return event
        }
    }

    func stop() {
        if let global { NSEvent.removeMonitor(global) }
        if let local { NSEvent.removeMonitor(local) }
        global = nil; local = nil
    }

    func evaluate() {
        guard let r = rect() else { onChange(false); return }
        let p = NSEvent.mouseLocation
        // Cạnh trên màn hình: con trỏ có thể nằm đúng y = maxY, nên so sánh đóng hai đầu.
        let inside = p.x >= r.minX && p.x <= r.maxX && p.y >= r.minY && p.y <= r.maxY + 1
        onChange(inside)
    }
}
