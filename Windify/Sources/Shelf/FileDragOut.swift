import AppKit

/// Kéo file RA khỏi đảo bằng phiên kéo của AppKit để đưa đi ĐÚNG file gốc (public.file-url), như kéo từ Finder.
/// (`onDrag` của SwiftUI luôn sao chép file sang thư mục cache rồi mới đưa đi, nên không dùng được.)
@MainActor
enum FileDragOut {
    /// View gốc của panel, nơi phiên kéo được bắt đầu. Đặt bởi IslandController.
    static weak var hostView: NSView?
    private static let source = Source()

    /// Gọi trong lúc xử lý sự kiện kéo chuột (vd. từ DragGesture). `onEnd` gọi khi phiên kéo kết thúc.
    @discardableResult
    static func begin(url: URL, onEnd: @escaping () -> Void) -> Bool {
        guard let view = hostView, let event = NSApp.currentEvent,
              event.type == .leftMouseDragged || event.type == .leftMouseDown else { return false }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        icon.size = NSSize(width: 48, height: 48)
        let item = NSDraggingItem(pasteboardWriter: url as NSURL)
        let p = view.convert(event.locationInWindow, from: nil)
        item.setDraggingFrame(NSRect(x: p.x - 24, y: p.y - 24, width: 48, height: 48), contents: icon)
        source.onEnd = onEnd
        view.beginDraggingSession(with: [item], event: event, source: source)
        Debug.log("bắt đầu kéo file gốc: \(url.lastPathComponent)")
        return true
    }

    private final class Source: NSObject, NSDraggingSource {
        var onEnd: (() -> Void)?
        func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
            // Trong app khác: cho phép chép hoặc di chuyển, đích quyết định (giống Finder).
            context == .outsideApplication ? [.copy, .move, .generic, .link] : [.copy]
        }
        func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
            Debug.log("kết thúc kéo file ra, thao tác=\(operation.rawValue)")
            let cb = onEnd; onEnd = nil
            DispatchQueue.main.async { cb?() }
        }
    }
}
