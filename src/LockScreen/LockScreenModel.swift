import Foundation
import Observation

/// Trạng thái hiển thị của lớp phủ màn hình khóa.
@MainActor @Observable
final class LockScreenModel {
    /// Điều khiển hiệu ứng hiện/ẩn (mờ dần).
    var visible = false
    /// Chế độ nghệ thuật toàn màn hình (ảnh bìa lớn + lời).
    private(set) var artworkMode = false
    @ObservationIgnored var onArtworkModeChange: ((Bool) -> Void)?

    func setArtworkMode(_ on: Bool) {
        guard on != artworkMode else { return }
        artworkMode = on
        onArtworkModeChange?(on)
    }
}
