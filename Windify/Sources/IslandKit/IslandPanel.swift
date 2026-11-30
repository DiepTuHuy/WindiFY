import AppKit

/// Cửa sổ trong suốt, không viền, nổi trên mọi thứ, không cướp focus.
final class IslandPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(contentRect: contentRect,
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered,
                   defer: false)
        // Phải cao hơn menu bar (24) và popup (101) để phủ lên chúng, nhưng THẤP hơn tầng cửa sổ kéo-thả (500):
        // macOS không gửi sự kiện kéo-thả cho cửa sổ nằm trên tầng đó (đã đo: 500 nhận, 999/1000 không nhận).
        level = NSWindow.Level(rawValue: 400)
        // Chỉ để kiểm thử tự động khi có một bản Windify khác đang chạy ở tầng cao hơn (bản cũ dùng 1000).
        if let raw = ProcessInfo.processInfo.environment["WINDIFY_PANEL_LEVEL"], let n = Int(raw) { level = NSWindow.Level(rawValue: n) }
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        isMovable = false
        isReleasedWhenClosed = false
        ignoresMouseEvents = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle, .transient]
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// Mặc định AppKit đẩy cửa sổ xuống dưới menu bar; ta muốn dán sát mép trên (vào notch).
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}
