import AppKit

/// Chỉ mục các ứng dụng đã cài (tên hiển thị → đường dẫn .app) để tìm biểu tượng của app nguồn của thông báo,
/// kể cả khi app không đang chạy (Lịch, Nhắc nhở, tác nhân nền của hệ thống...). Thuần dữ liệu nên kiểm thử được.
struct AppIndex: Sendable {
    private(set) var urls: [String: URL] = [:]

    /// Bỏ dấu, chữ thường, bỏ khoảng trắng thừa: "Tin Nhắn " và "tin nhan" cùng một khóa.
    static func normalize(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func lookup(_ name: String) -> URL? { urls[Self.normalize(name)] }

    /// Quét các thư mục (sâu tối đa 2 cấp: /Applications/Utilities/..., thư mục con của bộ Office...).
    static func build(directories: [URL]) -> AppIndex {
        var idx = AppIndex()
        let fm = FileManager.default
        func scan(_ dir: URL, depth: Int) {
            guard let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else { return }
            for url in items {
                if url.pathExtension == "app" { idx.register(app: url) }
                else if depth > 0, (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true { scan(url, depth: depth - 1) }
            }
        }
        for d in directories { scan(d, depth: 1) }
        return idx
    }

    private mutating func register(app url: URL) {
        var names = [url.deletingPathExtension().lastPathComponent, FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")]
        // Đọc thẳng hai khóa từ Info.plist rồi bỏ. KHÔNG dùng `Bundle(url:)`: Foundation giữ cache mọi Bundle + toàn bộ Info.plist mãi mãi
        // (quét ~vài trăm app tốn thêm ~5MB RAM thường trực; đã đo: nghỉ 18 -> 23MB, đảo mở với kính bật 99 -> 104MB).
        if let d = try? Data(contentsOf: url.appendingPathComponent("Contents/Info.plist")),
           let o = try? PropertyListSerialization.propertyList(from: d, options: [], format: nil) as? [String: Any] {
            for key in ["CFBundleDisplayName", "CFBundleName"] { if let n = o[key] as? String { names.append(n) } }
        }
        for n in names where !n.isEmpty {
            let k = Self.normalize(n)
            if urls[k] == nil { urls[k] = url }       // tên đầu tiên (thư mục ưu tiên đứng trước) thắng
        }
    }

    static var defaultDirectories: [URL] {
        ["/Applications", "/System/Applications", "/System/Applications/Utilities", "/System/Library/CoreServices/Applications",
         NSHomeDirectory() + "/Applications"].map { URL(fileURLWithPath: $0) }
    }
}

/// Biểu tượng app của một thông báo: app đang chạy → app đã cài (tra theo tên) → nil (giao diện sẽ vẽ chữ cái đầu).
/// Chỉ mục được dựng MỘT lần ở nền; kết quả được nhớ lại theo tên để hàng thông báo vẽ lại không tốn thêm.
final class AppIconResolver: @unchecked Sendable {
    static let shared = AppIconResolver()

    private let lock = NSLock()
    private var index: AppIndex?
    private var building = false
    private var cache: [String: NSImage] = [:]

    /// Bắt đầu dựng chỉ mục ở nền (gọi khi bật tính năng thông báo).
    func prepare() {
        lock.lock()
        if index != nil || building { lock.unlock(); return }
        building = true
        lock.unlock()
        DispatchQueue.global(qos: .utility).async { [self] in
            let built = AppIndex.build(directories: AppIndex.defaultDirectories)
            lock.lock(); index = built; building = false; lock.unlock()
        }
    }

    func icon(for name: String) -> NSImage? {
        let key = AppIndex.normalize(name)
        guard !key.isEmpty else { return nil }
        lock.lock()
        if let hit = cache[key] { lock.unlock(); return hit }
        let idx = index
        lock.unlock()

        var image: NSImage?
        if let running = NSWorkspace.shared.runningApplications.first(where: { $0.localizedName.map(AppIndex.normalize) == key }) {
            image = running.icon
        } else if let url = idx?.lookup(name) {
            image = NSWorkspace.shared.icon(forFile: url.path)
        } else if idx == nil {
            prepare()                    // chưa dựng xong: lần vẽ sau sẽ tìm được; không nhớ kết quả "không có"
            return nil
        }
        if let image {
            lock.lock(); cache[key] = image; lock.unlock()
        }
        return image
    }
}
