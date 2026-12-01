import Foundation
import CryptoKit
import Observation

/// Kho lịch sử clipboard: lưu JSON + file ảnh trong `directory`. Chỉ dùng trên main actor.
@MainActor @Observable
final class ClipboardStore {
    struct Recorded { var item: ClipItem; var isNew: Bool }

    private(set) var items: [ClipItem] = []
    var maxItems: Int { didSet { trim(); scheduleSave() } }
    @ObservationIgnored var onCapture: ((Recorded) -> Void)?

    let directory: URL
    private var imagesDirectory: URL { directory.appendingPathComponent("images", isDirectory: true) }
    private var indexURL: URL { directory.appendingPathComponent("clipboard.json") }
    @ObservationIgnored private var saveTask: Task<Void, Never>?

    init(directory: URL, maxItems: Int = 100) {
        self.directory = directory
        self.maxItems = maxItems
        try? FileManager.default.createDirectory(at: imagesDirectory, withIntermediateDirectories: true)
        load()
    }

    static var defaultDirectory: URL {
        // WINDIFY_DATA_DIR: dùng khi kiểm thử để không đụng vào lịch sử thật của người dùng.
        if let override = ProcessInfo.processInfo.environment["WINDIFY_DATA_DIR"] { return URL(fileURLWithPath: override) }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Windify/Clipboard", isDirectory: true)
    }

    func imageURL(for item: ClipItem) -> URL? {
        item.imageFile.map { imagesDirectory.appendingPathComponent($0) }
    }

    // MARK: Ghi nhận
    @discardableResult
    func record(_ capture: ClipCapture, source: String? = nil, now: Date = .now) -> Recorded? {
        var new: ClipItem
        switch capture {
        case .text(let raw):
            let text = String(raw.prefix(100_000))
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            let c = ClipboardClassifier.classify(text)
            new = ClipItem(kind: c.kind, text: text, detail: c.detail, createdAt: now, sourceApp: source)
        case .files(let paths):
            guard !paths.isEmpty else { return nil }
            new = ClipItem(kind: .file, text: paths.joined(separator: "\n"), createdAt: now, sourceApp: source)
        case .image(let png):
            let name = SHA256.hash(data: png).prefix(12).map { String(format: "%02x", $0) }.joined() + ".png"
            let url = imagesDirectory.appendingPathComponent(name)
            if !FileManager.default.fileExists(atPath: url.path) {
                guard (try? png.write(to: url, options: .atomic)) != nil else { return nil }
            }
            new = ClipItem(kind: .image, imageFile: name, createdAt: now, sourceApp: source)
        }

        let result: Recorded
        if let i = items.firstIndex(where: { $0.kind == new.kind && $0.text == new.text && $0.imageFile == new.imageFile }) {
            items[i].createdAt = now
            if source != nil { items[i].sourceApp = source }
            result = Recorded(item: items[i], isNew: false)
        } else {
            items.append(new)
            result = Recorded(item: new, isNew: true)
        }
        sortItems(); trim(); scheduleSave()
        onCapture?(result)
        return result
    }

    // MARK: Chỉnh sửa
    func togglePin(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].pinned.toggle()
        sortItems(); scheduleSave()
    }

    func delete(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        removeFiles(of: items[i])
        items.remove(at: i)
        scheduleSave()
    }

    func clearUnpinned() {
        items.filter { !$0.pinned }.forEach(removeFiles(of:))
        items.removeAll { !$0.pinned }
        scheduleSave()
    }

    /// Đưa mục lên đầu (sau khi người dùng chọn copy lại).
    func bump(_ id: UUID, now: Date = .now) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].createdAt = now
        sortItems(); scheduleSave()
    }

    // MARK: Nội bộ
    /// Ghim lên trước, sau đó mới nhất lên trước.
    private func sortItems() {
        items.sort { a, b in
            if a.pinned != b.pinned { return a.pinned }
            return a.createdAt > b.createdAt
        }
    }

    private func trim() {
        let unpinned = items.filter { !$0.pinned }
        guard unpinned.count > maxItems else { return }
        let drop = Set(unpinned.suffix(unpinned.count - maxItems).map(\.id))
        items.filter { drop.contains($0.id) }.forEach(removeFiles(of:))
        items.removeAll { drop.contains($0.id) }
    }

    private func removeFiles(of item: ClipItem) {
        guard let url = imageURL(for: item) else { return }
        // Nhiều mục có thể cùng một ảnh (tên theo hash); chỉ xóa khi không còn mục nào dùng.
        if items.filter({ $0.imageFile == item.imageFile && $0.id != item.id }).isEmpty {
            try? FileManager.default.removeItem(at: url)
        }
    }

    private func load() {
        guard let data = try? Data(contentsOf: indexURL) else { return }
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        items = (try? dec.decode([ClipItem].self, from: data)) ?? []
        sortItems()
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            self?.flush()
        }
    }

    /// Ghi ngay xuống đĩa (dùng khi thoát app và trong test).
    func flush() {
        saveTask?.cancel()
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        if let data = try? enc.encode(items) { try? data.write(to: indexURL, options: .atomic) }
    }
}
