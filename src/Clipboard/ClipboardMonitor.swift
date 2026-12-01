import AppKit

/// Theo dõi pasteboard hệ thống. macOS không có thông báo khi pasteboard đổi, nên phải hỏi `changeCount` định kỳ
/// (rẻ: chỉ so một số nguyên).
@MainActor
final class ClipboardMonitor {
    private let store: ClipboardStore
    private let pasteboard: NSPasteboard
    private var timer: Timer?
    private var lastCount: Int
    private var ownCount: Int = -1

    init(store: ClipboardStore, pasteboard: NSPasteboard = .general) {
        self.store = store
        self.pasteboard = pasteboard
        lastCount = pasteboard.changeCount
    }

    func start() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 0.4, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        t.tolerance = 0.15
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() { timer?.invalidate(); timer = nil }

    /// Gọi ngay sau khi chính Windify ghi vào pasteboard, để không lưu lại thứ vừa copy từ lịch sử.
    func markOwnWrite() { ownCount = pasteboard.changeCount }

    func poll() {
        let count = pasteboard.changeCount
        guard count != lastCount else { return }
        lastCount = count
        guard count != ownCount else { return }
        guard UserDefaults.standard.bool(forKey: Preferences.Key.clipboardEnabled) else { return }
        guard let capture = PasteboardReader.read(from: pasteboard) else { return }
        let source = NSWorkspace.shared.frontmostApplication?.localizedName
        store.record(capture, source: source)
    }

    // MARK: Ghi lại vào pasteboard
    func copy(_ item: ClipItem) {
        Debug.log("copy lại từ lịch sử: \(item.kind.rawValue) \(item.summary.prefix(30))")
        pasteboard.clearContents()
        switch item.kind {
        case .image:
            if let url = store.imageURL(for: item), let img = NSImage(contentsOf: url) { pasteboard.writeObjects([img]) }
        case .file:
            let urls = (item.text ?? "").split(separator: "\n").map { URL(fileURLWithPath: String($0)) as NSURL }
            pasteboard.writeObjects(urls)
        default:
            pasteboard.setString(item.text ?? "", forType: .string)
        }
        markOwnWrite()
        store.bump(item.id)
    }
}
