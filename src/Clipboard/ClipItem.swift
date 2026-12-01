import Foundation

struct ClipItem: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var kind: ClipKind
    /// text/link/color/otp/email: nội dung. file: các đường dẫn, mỗi dòng một đường dẫn.
    var text: String?
    /// link: tên miền; color: "#RRGGBB"; otp: mã.
    var detail: String?
    /// Tên file ảnh trong thư mục images/ (chỉ với kind == .image).
    var imageFile: String?
    var createdAt: Date
    var pinned: Bool = false
    var sourceApp: String?

    /// Chuỗi ngắn để hiển thị/ghi log.
    var summary: String {
        switch kind {
        case .image: "Ảnh"
        case .file: (text ?? "").split(separator: "\n").map { ($0 as NSString).lastPathComponent }.joined(separator: ", ")
        default: text ?? ""
        }
    }
}

/// Thứ vừa lấy từ pasteboard.
enum ClipCapture: Equatable {
    case text(String)
    case image(Data)      // PNG
    case files([String])  // đường dẫn
}
