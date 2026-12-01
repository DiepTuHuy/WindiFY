import AppKit

/// Phát hiện người dùng đang kéo FILE từ app khác (Finder, trình duyệt...) để đảo tự mở trang shelf khi kéo tới notch.
/// Trong lúc kéo, hệ thống chiếm vòng lặp sự kiện chuột nên không dựa vào monitor chuột được;
/// ta bắt nhịp bằng timer và nhìn vào pasteboard kéo-thả (`NSPasteboard.Name.drag`).
@MainActor
final class DragWatcher {
    var onDragChanged: ((Bool) -> Void)?
    /// Gọi mỗi nhịp khi đang giữ chuột, để cập nhật vị trí con trỏ (monitor chuột không chạy trong lúc kéo).
    var onTick: (() -> Void)?

    private var downMonitor: Any?
    private var timer: Timer?
    private var baseline = 0
    private(set) var isDraggingFiles = false

    func start() {
        downMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
            MainActor.assumeIsolated { self?.mouseDown() }
        }
    }

    func stop() {
        if let downMonitor { NSEvent.removeMonitor(downMonitor) }
        downMonitor = nil
        endTracking()
    }

    private func mouseDown() {
        baseline = NSPasteboard(name: .drag).changeCount
        timer?.invalidate()
        let t = Timer(timeInterval: 0.04, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        guard NSEvent.pressedMouseButtons & 1 != 0 else { endTracking(); return }
        if !isDraggingFiles {
            let pb = NSPasteboard(name: .drag)
            if pb.changeCount != baseline, (pb.types ?? []).contains(.fileURL) {
                isDraggingFiles = true
                Debug.log("đang kéo file")
                onDragChanged?(true)
            }
        }
        onTick?()
    }

    private func endTracking() {
        timer?.invalidate(); timer = nil
        if isDraggingFiles {
            isDraggingFiles = false
            Debug.log("hết kéo file")
            onDragChanged?(false)
        }
    }
}
