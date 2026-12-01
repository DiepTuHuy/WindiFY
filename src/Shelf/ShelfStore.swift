import Foundation
import Observation

/// Kho shelf: danh sách file tạm thời người dùng kéo vào notch. Lưu bookmark, không sao chép file.
@MainActor @Observable
final class ShelfStore {
    private(set) var entries: [ShelfEntry] = []
    var maxItems = 60

    private var items: [ShelfItem] = []
    private let indexURL: URL
    @ObservationIgnored private var saveTask: Task<Void, Never>?

    init(directory: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        indexURL = directory.appendingPathComponent("shelf.json")
        load()
        refresh()
    }

    static var defaultDirectory: URL {
        if let o = ProcessInfo.processInfo.environment["WINDIFY_DATA_DIR"] { return URL(fileURLWithPath: o) }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Windify/Shelf", isDirectory: true)
    }

    // MARK: Thêm / xóa
    /// Thêm các file vào shelf. Trả về số mục THỰC SỰ được thêm (bỏ qua file trùng và file không tồn tại).
    @discardableResult
    func add(_ urls: [URL], now: Date = .now) -> Int {
        var added = 0
        for raw in urls where raw.isFileURL {
            let url = raw.standardizedFileURL
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            // Kiểm tra trùng cả với các mục vừa thêm trong cùng lượt này (entries chưa được cập nhật).
            if items.contains(where: { $0.lastPath == url.path }) || entries.contains(where: { $0.url.standardizedFileURL.path == url.path }) { continue }
            guard let bookmark = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) else { continue }
            items.insert(ShelfItem(bookmark: bookmark, lastPath: url.path, addedAt: now), at: 0)
            added += 1
        }
        if items.count > maxItems { items = Array(items.prefix(maxItems)) }
        if added > 0 { refresh(); scheduleSave() }
        return added
    }

    func remove(_ id: UUID) {
        items.removeAll { $0.id == id }
        refresh(); scheduleSave()
    }

    func clear() {
        items.removeAll()
        refresh(); scheduleSave()
    }

    /// Xóa các mục mà file đã không còn.
    func removeMissing() {
        items.removeAll { item in entries.first { $0.id == item.id }?.exists == false }
        refresh(); scheduleSave()
    }

    // MARK: Giải quyết bookmark
    /// Tính lại đường dẫn của từng mục (file có thể đã được di chuyển, đổi tên hoặc xóa).
    func refresh() {
        var changed = false
        var out: [ShelfEntry] = []
        for i in items.indices {
            var stale = false
            var url: URL? = try? URL(resolvingBookmarkData: items[i].bookmark,
                                     options: [.withoutUI, .withoutMounting], relativeTo: nil, bookmarkDataIsStale: &stale)
            if url == nil { url = URL(fileURLWithPath: items[i].lastPath) }
            let resolved = url!
            let exists = FileManager.default.fileExists(atPath: resolved.path)
            if exists, resolved.path != items[i].lastPath {
                items[i].lastPath = resolved.path
                if stale, let fresh = try? resolved.bookmarkData() { items[i].bookmark = fresh }
                changed = true
            }
            out.append(ShelfEntry(item: items[i], url: resolved, exists: exists))
        }
        if out != entries { entries = out }
        if changed { scheduleSave() }
    }

    // MARK: Lưu
    private func load() {
        guard let data = try? Data(contentsOf: indexURL) else { return }
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        items = (try? dec.decode([ShelfItem].self, from: data)) ?? []
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            self?.flush()
        }
    }

    func flush() {
        saveTask?.cancel()
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        if let data = try? enc.encode(items) { try? data.write(to: indexURL, options: .atomic) }
    }
}
