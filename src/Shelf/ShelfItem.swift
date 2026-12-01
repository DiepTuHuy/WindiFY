import Foundation

/// Một mục trên shelf: chỉ lưu THAM CHIẾU tới file (bookmark), không sao chép file.
/// Bookmark tự theo file khi nó bị di chuyển/đổi tên trên cùng ổ đĩa.
struct ShelfItem: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var bookmark: Data
    /// Đường dẫn lần cuối biết được (dự phòng khi bookmark hỏng).
    var lastPath: String
    var addedAt: Date
}

/// Mục đã được giải quyết thành đường dẫn thật để hiển thị.
struct ShelfEntry: Identifiable, Equatable {
    var item: ShelfItem
    var url: URL
    var exists: Bool
    var id: UUID { item.id }
    var name: String { url.lastPathComponent }
}
